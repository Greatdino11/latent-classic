# Latent Classic: builds an armv7 iOS 6 app with the clang and ld that ship with current Xcode.
# Current Xcode can no longer *target* iOS 6 from its IDE, but its compiler and linker still produce armv7;
# all they need is an SDK whose library stubs include armv7 (iOS 10.3 or older). See README.md.

-include local.mk   # your own settings, not in git: PHONE = 192.168.x.y, KEY = ~/.ssh/your_key

SDK      ?= $(CURDIR)/sdk/iPhoneOS9.3.sdk
PHONE    ?= iphone.local
KEY      ?= ~/.ssh/id_rsa_iphone4s
SSH_OPTS ?= -i $(KEY) -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa \
            -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1 \
            -o Ciphers=+aes128-cbc,aes256-cbc,3des-cbc

APP      = build/Latent.app
BIN      = $(APP)/LatentClassic
SOURCES  = $(wildcard Sources/*.m)
OBJECTS  = $(patsubst Sources/%.m,build/obj/%.o,$(SOURCES))
CC       = xcrun clang
TARGET   = -target armv7-apple-ios6.0 -isysroot $(SDK)
CFLAGS   = $(TARGET) -fobjc-arc -Os -g0 -Wall -Wno-deprecated-declarations -Wunguarded-availability \
           -fno-objc-msgsend-selector-stubs -fno-stack-check
FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore AVFoundation CoreMedia CoreVideo OpenGLES GLKit ImageIO \
             AssetsLibrary MobileCoreServices
LDFLAGS  = $(TARGET) $(addprefix -framework ,$(FRAMEWORKS)) -dead_strip

.PHONY: all clean install launch luts check-sdk sdk copy-key

all: check-sdk $(APP)

check-sdk:
	@test -d "$(SDK)" || { echo "No SDK at $(SDK). See README.md, 'Getting an SDK'."; exit 1; }

# The app's entry point must be ARM code: today's ld records a Thumb main in LC_MAIN without the Thumb bit,
# so iOS 6's dyld would jump into it in ARM mode and die with SIGILL on the first instruction.
build/obj/main.o: Sources/main.m Sources/*.h
	@mkdir -p build/obj
	$(CC) $(CFLAGS) -marm -c $< -o $@

build/obj/%.o: Sources/%.m Sources/*.h
	@mkdir -p build/obj
	$(CC) $(CFLAGS) -c $< -o $@

$(BIN): $(OBJECTS)
	@mkdir -p $(APP)
	$(CC) $(LDFLAGS) $(OBJECTS) -o $@

$(APP): $(BIN) Info.plist Resources/Stocks.plist
	cp Info.plist $(APP)/Info.plist
	plutil -convert binary1 $(APP)/Info.plist
	printf 'APPL????' > $(APP)/PkgInfo
	cp Resources/*.png Resources/Stocks.plist $(APP)/
	mkdir -p $(APP)/LUTs && cp Resources/LUTs/*.lut $(APP)/LUTs/
	codesign --force --sign - --timestamp=none $(APP)
	@echo "Built $(APP)"

# Re-bake the film stocks from Latent's Swift source (needs ~/Developer/Cam).
luts:
	Tools/bake.sh

# Copy to the phone and refresh the home screen. Asks for the phone's root/mobile password unless you set up a key.
install: all
	ssh $(SSH_OPTS) root@$(PHONE) 'rm -rf /Applications/Latent.app'
	scp $(SSH_OPTS) -r $(APP) root@$(PHONE):/Applications/
	ssh $(SSH_OPTS) root@$(PHONE) 'chown -R root:admin /Applications/Latent.app && chmod 755 /Applications/Latent.app/LatentClassic && su mobile -c uicache'

# Fetch the iPhoneOS 9.3 SDK (headers + armv7 stubs) from github.com/theos/sdks and make it work with today's ld.
sdk:
	mkdir -p sdk && rm -rf sdk/theos-sdks
	git clone -q --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks.git sdk/theos-sdks
	cd sdk/theos-sdks && git sparse-checkout set iPhoneOS9.3.sdk
	rm -rf sdk/iPhoneOS9.3.sdk && mv sdk/theos-sdks/iPhoneOS9.3.sdk sdk/ && rm -rf sdk/theos-sdks
	python3 -I Tools/fix-sdk.py sdk/iPhoneOS9.3.sdk

# One time: put your public key on the phone. Asks for the phone's root password.
copy-key:
	cat $(KEY).pub | ssh $(SSH_OPTS) root@$(PHONE) 'mkdir -p /var/root/.ssh && chmod 700 /var/root/.ssh && cat >> /var/root/.ssh/authorized_keys && chmod 600 /var/root/.ssh/authorized_keys'

# Open the app on the phone (through SpringBoard, via its latentclassic:// URL).
launch:
	ssh $(SSH_OPTS) root@$(PHONE) 'su mobile -c "sbopenurl latentclassic://"'

clean:
	rm -rf build/obj build/Latent.app
