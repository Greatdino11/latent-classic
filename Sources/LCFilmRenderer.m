#import "LCFilmRenderer.h"
#import "LCStock.h"

#define GLSL(...) #__VA_ARGS__

static const char *kVertex = GLSL(
    attribute vec2 aPos;
    uniform mat3 uPosMat;
    uniform mat3 uTexMat;
    varying highp vec2 vPos;
    varying highp vec2 vTex;
    void main() {
        vec2 uv = aPos * 0.5 + 0.5;
        vec3 p = uPosMat * vec3(uv, 1.0);
        vPos = p.xy;
        vTex = (uTexMat * vec3(p.xy, 1.0)).xy;
        gl_Position = vec4(aPos, 0.0, 1.0);
    }
);

// Highlight mask, as Latent does it for JPEGs: luma of linear light over 0.62, minus one, in four taps.
static const char *kHighlight = GLSL(
    precision highp float;
    varying vec2 vTex;
    uniform sampler2D uSrc;
    uniform vec2 uSpread;
    uniform float uGain;
    float hot(vec2 t) {
        vec3 c = texture2D(uSrc, t).rgb;
        float l = dot(c * c, vec3(0.2126, 0.7152, 0.0722));   // c*c: close enough to sRGB -> linear
        return clamp(l * uGain - 1.0, 0.0, 1.0);
    }
    void main() {
        float m = hot(vTex + uSpread * vec2(-1.0, -1.0)) + hot(vTex + uSpread * vec2(1.0, -1.0))
                + hot(vTex + uSpread * vec2(-1.0, 1.0)) + hot(vTex + uSpread * vec2(1.0, 1.0));
        gl_FragColor = vec4(vec3(m * 0.25), 1.0);
    }
);

static const char *kBlur = GLSL(
    precision mediump float;
    varying highp vec2 vTex;
    uniform sampler2D uSrc;
    uniform highp vec2 uStep;
    void main() {
        float s = texture2D(uSrc, vTex).r * 0.2042;
        s += (texture2D(uSrc, vTex + uStep).r + texture2D(uSrc, vTex - uStep).r) * 0.1802;
        s += (texture2D(uSrc, vTex + uStep * 2.0).r + texture2D(uSrc, vTex - uStep * 2.0).r) * 0.1238;
        s += (texture2D(uSrc, vTex + uStep * 3.0).r + texture2D(uSrc, vTex - uStep * 3.0).r) * 0.0663;
        s += (texture2D(uSrc, vTex + uStep * 4.0).r + texture2D(uSrc, vTex - uStep * 4.0).r) * 0.0276;
        gl_FragColor = vec4(vec3(s), 1.0);
    }
);

static const char *kPrint = GLSL(
    precision highp float;
    varying vec2 vPos;
    varying vec2 vTex;
    uniform sampler2D uSrc;
    uniform sampler2D uLUT;
    uniform sampler2D uGlow;
    uniform vec2 uSize;
    uniform vec3 uHalTint;
    uniform float uHal;
    uniform float uBloom;
    uniform float uVig;
    uniform float uGrain;
    uniform float uGrainScale;
    uniform float uMono;
    uniform float uSeed;

    vec3 lut(vec3 c) {
        c = clamp(c, 0.0, 1.0) * 31.0;
        float b0 = floor(c.b);
        float b1 = min(b0 + 1.0, 31.0);
        float y = (c.g + 0.5) / 32.0;
        vec3 s0 = texture2D(uLUT, vec2((b0 * 32.0 + c.r + 0.5) / 1024.0, y)).rgb;
        vec3 s1 = texture2D(uLUT, vec2((b1 * 32.0 + c.r + 0.5) / 1024.0, y)).rgb;
        return mix(s0, s1, c.b - b0);
    }

    // Hash without sine (Dave Hoskins): stable in fp32 for pixel coordinates in the thousands.
    float hash(vec2 p) {
        vec3 p3 = fract(vec3(p.xyx + uSeed) * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.x + p3.y) * p3.z);
    }
    float vnoise(vec2 p) {
        vec2 i = floor(p);
        vec2 f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
                   mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y) - 0.5;
    }

    void main() {
        vec3 col = lut(texture2D(uSrc, vTex).rgb);

        // Halation (tinted) and bloom (neutral) from the blurred highlight mask, added in linear light.
        float m = texture2D(uGlow, vPos).r;
        vec3 lin = col * col;
        lin += m * (uHalTint * uHal * 0.5 + vec3(uBloom * 0.3));
        col = sqrt(lin);

        // Vignette.
        float aspect = uSize.x / uSize.y;
        vec2 q = (vPos - 0.5) * 2.0 * vec2(aspect, 1.0);
        float r = length(q) / length(vec2(aspect, 1.0));
        col *= 1.0 - uVig * 0.85 * smoothstep(0.4, 1.25, r);

        // Grain, strongest in the midtones.
        vec2 gp = vPos * uSize / uGrainScale;
        float l = dot(col, vec3(0.2126, 0.7152, 0.0722));
        float w = 0.35 + 2.6 * l * (1.0 - l);
        vec3 g;
        if (PREVIEW > 0.5) {
            g = vec3(hash(gp) - 0.5) * 0.7;   // one hash a pixel: cheap enough for the live view
        } else {
            float n = 0.85 * vnoise(gp) + 0.53 * vnoise(gp * 0.385 + 17.0);
            vec3 c = vec3(vnoise(gp + 41.0), vnoise(gp + 83.0), vnoise(gp * 0.385 + 131.0));
            g = mix(vec3(n), vec3(n) * 0.82 + c * 0.3, 1.0 - uMono);
        }
        col += g * (0.008 + 0.05 * uGrain) * 6.0 * w;
        gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
    }
);

typedef struct { GLuint program; GLint posMat, texMat; } LCProgram;

static GLuint compile(GLenum type, const char *src, const char *defines) {
    GLuint s = glCreateShader(type);
    const char *parts[2] = { defines, src };
    glShaderSource(s, 2, parts, NULL);
    glCompileShader(s);
    GLint ok = 0; glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) { char log[1024]; glGetShaderInfoLog(s, sizeof log, NULL, log); NSLog(@"Latent shader error: %s", log); }
    return s;
}

static LCProgram linkProgram(const char *fragment, const char *defines) {
    LCProgram p;
    p.program = glCreateProgram();
    GLuint v = compile(GL_VERTEX_SHADER, kVertex, ""), f = compile(GL_FRAGMENT_SHADER, fragment, defines);
    glAttachShader(p.program, v); glAttachShader(p.program, f);
    glBindAttribLocation(p.program, 0, "aPos");
    glLinkProgram(p.program);
    GLint ok = 0; glGetProgramiv(p.program, GL_LINK_STATUS, &ok);
    if (!ok) { char log[1024]; glGetProgramInfoLog(p.program, sizeof log, NULL, log); NSLog(@"Latent link error: %s", log); }
    glDeleteShader(v); glDeleteShader(f);
    p.posMat = glGetUniformLocation(p.program, "uPosMat");
    p.texMat = glGetUniformLocation(p.program, "uTexMat");
    return p;
}

static GLKMatrix3 rowsMatrix(float y0, float y1) {   // viewport uv -> frame position, rows y0..y1
    return GLKMatrix3Make(1, 0, 0,  0, y1 - y0, 0,  0, y0, 1);
}

@implementation LCFilmRenderer {
    BOOL _preview;
    LCProgram _print, _highlight, _blur;
    GLuint _quad, _lut;
    GLuint _glowTex[2], _glowFBO[2];
    int _glowW, _glowH;
}

- (id)initForPreview:(BOOL)preview {
    if ((self = [super init])) {
        _preview = preview;
        _print = linkProgram(kPrint, preview ? "#define PREVIEW 1.0\n" : "#define PREVIEW 0.0\n");
        _highlight = linkProgram(kHighlight, "\n");
        _blur = linkProgram(kBlur, "\n");
        static const GLfloat quad[] = { -1, -1,  1, -1,  -1, 1,  1, 1 };
        glGenBuffers(1, &_quad);
        glBindBuffer(GL_ARRAY_BUFFER, _quad);
        glBufferData(GL_ARRAY_BUFFER, sizeof quad, quad, GL_STATIC_DRAW);
    }
    return self;
}

static void textureParams(GLenum filter) {
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, filter);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, filter);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
}

- (void)setStock:(LCStock *)stock {
    if (stock == _stock) return;
    _stock = stock;
    NSData *data = [stock lutData];
    if (!_lut) glGenTextures(1, &_lut);
    glBindTexture(GL_TEXTURE_2D, _lut);
    textureParams(GL_LINEAR);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 1024, 32, 0, GL_RGBA, GL_UNSIGNED_BYTE, data.bytes);
}

- (void)ensureGlowSize:(int)w :(int)h {
    if (w == _glowW && h == _glowH) return;
    [self deleteGlow];
    _glowW = w; _glowH = h;
    glGenTextures(2, _glowTex); glGenFramebuffers(2, _glowFBO);
    for (int i = 0; i < 2; i++) {
        glBindTexture(GL_TEXTURE_2D, _glowTex[i]);
        textureParams(GL_LINEAR);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
        glBindFramebuffer(GL_FRAMEBUFFER, _glowFBO[i]);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, _glowTex[i], 0);
    }
}

- (void)deleteGlow {
    if (_glowW) { glDeleteTextures(2, _glowTex); glDeleteFramebuffers(2, _glowFBO); }
    _glowW = _glowH = 0;
}

- (void)drawQuad:(LCProgram)p posMat:(GLKMatrix3)posMat texMat:(GLKMatrix3)texMat {
    glUseProgram(p.program);
    glUniformMatrix3fv(p.posMat, 1, GL_FALSE, posMat.m);
    glUniformMatrix3fv(p.texMat, 1, GL_FALSE, texMat.m);
    glBindBuffer(GL_ARRAY_BUFFER, _quad);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, 0);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
}

- (void)buildGlowFromTexture:(GLuint)source sourceSize:(CGSize)sourceSize texMatrix:(GLKMatrix3)texMatrix
                   frameSize:(CGSize)frameSize {
    int w = MAX(8, (int)(frameSize.width / 8)), h = MAX(8, (int)(frameSize.height / 8));
    [self ensureGlowSize:w :h];
    glDisable(GL_BLEND);

    glBindFramebuffer(GL_FRAMEBUFFER, _glowFBO[0]);
    glViewport(0, 0, w, h);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, source);
    glUseProgram(_highlight.program);
    glUniform1i(glGetUniformLocation(_highlight.program, "uSrc"), 0);
    // Spread the four taps over the 8x8 block each glow pixel covers.
    glUniform2f(glGetUniformLocation(_highlight.program, "uSpread"), 2.0f / sourceSize.width, 2.0f / sourceSize.height);
    float gain = powf(2.0f, self.stock.exposureBias) / 0.62f;   // the LUT has the bias baked in; the mask needs it too
    glUniform1f(glGetUniformLocation(_highlight.program, "uGain"), gain);
    [self drawQuad:_highlight posMat:GLKMatrix3Identity texMat:texMatrix];

    // Gaussian of about 1.4% of the short side (Latent's wide halation), done twice for a smooth falloff.
    float sigma = MIN(frameSize.width, frameSize.height) * 0.014f / 8.0f;
    float step = MAX(1.0f, sigma / 2.0f);
    glUseProgram(_blur.program);
    glUniform1i(glGetUniformLocation(_blur.program, "uSrc"), 0);
    GLint stepLoc = glGetUniformLocation(_blur.program, "uStep");
    for (int pass = 0; pass < 4; pass++) {
        BOOL horizontal = (pass % 2) == 0;
        glBindFramebuffer(GL_FRAMEBUFFER, _glowFBO[horizontal ? 1 : 0]);
        glBindTexture(GL_TEXTURE_2D, _glowTex[horizontal ? 0 : 1]);
        glUniform2f(stepLoc, horizontal ? step / w : 0, horizontal ? 0 : step / h);
        [self drawQuad:_blur posMat:GLKMatrix3Identity texMat:GLKMatrix3Identity];
    }
}

- (void)drawPrintFromTexture:(GLuint)source texMatrix:(GLKMatrix3)texMatrix frameSize:(CGSize)frameSize
                    rowsFrom:(float)y0 to:(float)y1 flipY:(BOOL)flipY seed:(float)seed {
    LCStock *s = self.stock;
    GLuint p = _print.program;
    glUseProgram(p);
    glActiveTexture(GL_TEXTURE0); glBindTexture(GL_TEXTURE_2D, source);
    glActiveTexture(GL_TEXTURE1); glBindTexture(GL_TEXTURE_2D, _lut);
    glActiveTexture(GL_TEXTURE2); glBindTexture(GL_TEXTURE_2D, _glowTex[0]);
    glActiveTexture(GL_TEXTURE0);
    glUniform1i(glGetUniformLocation(p, "uSrc"), 0);
    glUniform1i(glGetUniformLocation(p, "uLUT"), 1);
    glUniform1i(glGetUniformLocation(p, "uGlow"), 2);
    glUniform2f(glGetUniformLocation(p, "uSize"), frameSize.width, frameSize.height);
    glUniform3f(glGetUniformLocation(p, "uHalTint"), s.halationR, s.halationG, s.halationB);
    glUniform1f(glGetUniformLocation(p, "uHal"), s.halation);
    glUniform1f(glGetUniformLocation(p, "uBloom"), s.bloom);
    glUniform1f(glGetUniformLocation(p, "uVig"), s.vignette);
    glUniform1f(glGetUniformLocation(p, "uGrain"), s.grain);
    float shortSide = MIN(frameSize.width, frameSize.height);
    glUniform1f(glGetUniformLocation(p, "uGrainScale"), MAX(1.0f, shortSide / 2400.0f) * s.grainSize);
    glUniform1f(glGetUniformLocation(p, "uMono"), s.mono ? 1 : 0);
    glUniform1f(glGetUniformLocation(p, "uSeed"), seed);
    [self drawQuad:_print posMat:flipY ? rowsMatrix(y1, y0) : rowsMatrix(y0, y1) texMat:texMatrix];
}

- (void)deleteGLObjects {
    [self deleteGlow];
    if (_lut) glDeleteTextures(1, &_lut);
    _lut = 0; _stock = nil;
    glDeleteBuffers(1, &_quad);
    glDeleteProgram(_print.program); glDeleteProgram(_highlight.program); glDeleteProgram(_blur.program);
}

@end
