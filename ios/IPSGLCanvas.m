#import "IPSGLCanvas.h"
#import <QuartzCore/QuartzCore.h>
#import <OpenGLES/ES2/gl.h>
#import <OpenGLES/ES2/glext.h>

static const char *kVertSrc =
    "attribute vec2 aPos;\n"
    "attribute vec2 aUV;\n"
    "varying vec2 vUV;\n"
    "void main() {\n"
    "  gl_Position = vec4(aPos, 0.0, 1.0);\n"
    "  vUV = aUV;\n"
    "}\n";

static const char *kFragSrc =
    "precision mediump float;\n"
    "varying vec2 vUV;\n"
    "uniform sampler2D uTex;\n"
    "void main() {\n"
    "  vec3 rgb = texture2D(uTex, vUV).rgb;\n"
    "  gl_FragColor = vec4(rgb, 1.0);\n"
    "}\n";

@implementation IPSGLCanvas {
    EAGLContext *_context;
    GLuint _framebuffer;
    GLuint _renderbuffer;
    GLuint _program;
    GLuint _texture;
    GLint _backingWidth;
    GLint _backingHeight;
    NSUInteger _textureWidth;
    NSUInteger _textureHeight;
    CGRect _videoRectInPoints;
    BOOL _ready;
    BOOL _needsBufferStorage;
    BOOL _hasValidBaseFrame;
    void *_solidScratch;
    size_t _solidScratchCap;
}
@synthesize textureWidth = _textureWidth, textureHeight = _textureHeight, videoRectInPoints = _videoRectInPoints, ready = _ready, hasValidBaseFrame = _hasValidBaseFrame;

+ (Class)layerClass {
    return [CAEAGLLayer class];
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.opaque = YES;
        self.backgroundColor = [UIColor colorWithRed:0.102 green:0.094 blue:0.086 alpha:1.0];
        self.contentScaleFactor = [[UIScreen mainScreen] scale];
        CAEAGLLayer *glLayer = (CAEAGLLayer *)self.layer;
        glLayer.opaque = YES;
        glLayer.drawableProperties = [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithBool:NO], kEAGLDrawablePropertyRetainedBacking,
            kEAGLColorFormatRGBA8, kEAGLDrawablePropertyColorFormat,
            nil];
        _needsBufferStorage = YES;
    }
    return self;
}

- (void)dealloc {
    [self teardown];
    if (_solidScratch) {
        free(_solidScratch);
        _solidScratch = NULL;
        _solidScratchCap = 0;
    }
    [super dealloc];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _needsBufferStorage = YES;
    [self updateVideoRect];
    if (_ready) {
        [self ensureStorage];
        [self renderNow];
    }
}

- (void)updateVideoRect {
    CGRect bounds = self.bounds;
    if (_textureWidth == 0 || _textureHeight == 0 || bounds.size.width <= 0 || bounds.size.height <= 0) {
        _videoRectInPoints = bounds;
        return;
    }
    CGFloat scale = MIN(bounds.size.width / (CGFloat)_textureWidth, bounds.size.height / (CGFloat)_textureHeight);
    CGFloat w = (CGFloat)_textureWidth * scale;
    CGFloat h = (CGFloat)_textureHeight * scale;
    _videoRectInPoints = CGRectMake((bounds.size.width - w) * 0.5, (bounds.size.height - h) * 0.5, w, h);
}

- (GLuint)compileShader:(GLenum)type source:(const char *)src {
    GLuint s = glCreateShader(type);
    if (!s) return 0;
    glShaderSource(s, 1, &src, NULL);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        glDeleteShader(s);
        return 0;
    }
    return s;
}

- (BOOL)setupGL {
    if (_ready && _context) return YES;
    _context = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2];
    if (!_context || ![EAGLContext setCurrentContext:_context]) {
        [_context release];
        _context = nil;
        return NO;
    }

    glGenFramebuffers(1, &_framebuffer);
    glGenRenderbuffers(1, &_renderbuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, _renderbuffer);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, _renderbuffer);

    GLuint vs = [self compileShader:GL_VERTEX_SHADER source:kVertSrc];
    GLuint fs = [self compileShader:GL_FRAGMENT_SHADER source:kFragSrc];
    if (!vs || !fs) {
        if (vs) glDeleteShader(vs);
        if (fs) glDeleteShader(fs);
        [self teardown];
        return NO;
    }

    _program = glCreateProgram();
    glAttachShader(_program, vs);
    glAttachShader(_program, fs);
    glBindAttribLocation(_program, 0, "aPos");
    glBindAttribLocation(_program, 1, "aUV");
    glLinkProgram(_program);
    glDeleteShader(vs);
    glDeleteShader(fs);

    GLint linked = 0;
    glGetProgramiv(_program, GL_LINK_STATUS, &linked);
    if (!linked) {
        [self teardown];
        return NO;
    }

    glUseProgram(_program);
    GLint uTex = glGetUniformLocation(_program, "uTex");
    glUniform1i(uTex, 0);

    glDisable(GL_DEPTH_TEST);
    glDisable(GL_BLEND);

    _ready = YES;
    _needsBufferStorage = YES;
    [self ensureStorage];
    return YES;
}

- (void)ensureStorage {
    if (!_ready || !_context || !_needsBufferStorage) return;
    if (self.bounds.size.width <= 0 || self.bounds.size.height <= 0) return;
    [EAGLContext setCurrentContext:_context];
    glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, _renderbuffer);
    [_context renderbufferStorage:GL_RENDERBUFFER fromDrawable:(CAEAGLLayer *)self.layer];
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_WIDTH, &_backingWidth);
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_HEIGHT, &_backingHeight);
    _needsBufferStorage = NO;
}

- (BOOL)configureTextureWidth:(NSUInteger)width height:(NSUInteger)height {
    if (width == 0 || height == 0) return NO;
    if (!_ready && ![self setupGL]) return NO;
    [EAGLContext setCurrentContext:_context];

    if (_texture && _textureWidth == width && _textureHeight == height) {
        return YES;
    }

    if (_texture) {
        glDeleteTextures(1, &_texture);
        _texture = 0;
    }

    glGenTextures(1, &_texture);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, _texture);
    GLint filter = (width >= 2048) ? GL_NEAREST : GL_LINEAR;
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, filter);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, filter);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

    glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
    void *initialZero = calloc(width * height, 4);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, (GLsizei)width, (GLsizei)height, 0,
                 GL_BGRA_EXT, GL_UNSIGNED_BYTE, initialZero);
    if (initialZero) free(initialZero);

    _textureWidth = width;
    _textureHeight = height;
    _hasValidBaseFrame = NO;
    [self updateVideoRect];
    return YES;
}

- (void)uploadFullBGRX:(const void *)bytes width:(NSUInteger)width height:(NSUInteger)height {
    if (!bytes) return;
    if (![self configureTextureWidth:width height:height]) return;
    [EAGLContext setCurrentContext:_context];
    glBindTexture(GL_TEXTURE_2D, _texture);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, (GLsizei)width, (GLsizei)height,
                    GL_BGRA_EXT, GL_UNSIGNED_BYTE, bytes);
    _hasValidBaseFrame = YES;
}

- (void)uploadTileBGRX:(const void *)bytes x:(NSUInteger)x y:(NSUInteger)y width:(NSUInteger)w height:(NSUInteger)h {
    [self uploadTileBGRX:bytes x:x y:y width:w height:h isKeyframe:NO];
}

- (void)uploadTileBGRX:(const void *)bytes x:(NSUInteger)x y:(NSUInteger)y width:(NSUInteger)w height:(NSUInteger)h isKeyframe:(BOOL)isKF {
    if (!bytes || !_texture || (!isKF && !_hasValidBaseFrame) || w == 0 || h == 0) return;
    if (x + w > _textureWidth || y + h > _textureHeight) return;
    [EAGLContext setCurrentContext:_context];
    glBindTexture(GL_TEXTURE_2D, _texture);
    glTexSubImage2D(GL_TEXTURE_2D, 0, (GLint)x, (GLint)y, (GLsizei)w, (GLsizei)h,
                    GL_BGRA_EXT, GL_UNSIGNED_BYTE, bytes);
}

- (void)uploadSolidBGRX:(uint32_t)bgrx x:(NSUInteger)x y:(NSUInteger)y width:(NSUInteger)w height:(NSUInteger)h isKeyframe:(BOOL)isKF {
    if (!_texture || (!isKF && !_hasValidBaseFrame) || w == 0 || h == 0) return;
    if (x + w > _textureWidth || y + h > _textureHeight) return;
    size_t needed = (size_t)w * (size_t)h * 4;
    if (_solidScratchCap < needed) {
        void *nb = realloc(_solidScratch, needed);
        if (!nb) return;
        _solidScratch = nb;
        _solidScratchCap = needed;
    }
    memset_pattern4(_solidScratch, &bgrx, needed);
    [EAGLContext setCurrentContext:_context];
    glBindTexture(GL_TEXTURE_2D, _texture);
    glTexSubImage2D(GL_TEXTURE_2D, 0, (GLint)x, (GLint)y, (GLsizei)w, (GLsizei)h,
                    GL_BGRA_EXT, GL_UNSIGNED_BYTE, _solidScratch);
}

- (void)markBaseFrameValid {
    if (_texture && _textureWidth > 0 && _textureHeight > 0) {
        _hasValidBaseFrame = YES;
    }
}

- (void)clearToBackground {
    _hasValidBaseFrame = NO;
    if (!_ready || !_context) return;
    [self ensureStorage];
    [EAGLContext setCurrentContext:_context];
    glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);
    glViewport(0, 0, _backingWidth, _backingHeight);
    glClearColor(0.102f, 0.094f, 0.086f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    glBindRenderbuffer(GL_RENDERBUFFER, _renderbuffer);
    [_context presentRenderbuffer:GL_RENDERBUFFER];
}

- (void)renderNow {
    if (!_ready || !_context || !_texture || !_hasValidBaseFrame || _textureWidth == 0 || _textureHeight == 0) return;
    [self ensureStorage];
    if (_backingWidth <= 0 || _backingHeight <= 0) return;

    [EAGLContext setCurrentContext:_context];
    glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);
    glViewport(0, 0, _backingWidth, _backingHeight);
    glClearColor(0.102f, 0.094f, 0.086f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);

    CGFloat scale = MIN((CGFloat)_backingWidth / (CGFloat)_textureWidth,
                        (CGFloat)_backingHeight / (CGFloat)_textureHeight);
    CGFloat ndcW = ((CGFloat)_textureWidth * scale) / (CGFloat)_backingWidth;
    CGFloat ndcH = ((CGFloat)_textureHeight * scale) / (CGFloat)_backingHeight;

    const GLfloat verts[8] = {
        (GLfloat)-ndcW, (GLfloat)-ndcH,
        (GLfloat) ndcW, (GLfloat)-ndcH,
        (GLfloat)-ndcW, (GLfloat) ndcH,
        (GLfloat) ndcW, (GLfloat) ndcH
    };
    const GLfloat uvs[8] = {
        0.0f, 1.0f,
        1.0f, 1.0f,
        0.0f, 0.0f,
        1.0f, 0.0f
    };

    glUseProgram(_program);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, _texture);

    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, verts);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 0, uvs);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

    glBindRenderbuffer(GL_RENDERBUFFER, _renderbuffer);
    [_context presentRenderbuffer:GL_RENDERBUFFER];
}

- (void)teardown {
    if (_context) {
        [EAGLContext setCurrentContext:_context];
        if (_texture) { glDeleteTextures(1, &_texture); _texture = 0; }
        if (_program) { glDeleteProgram(_program); _program = 0; }
        if (_framebuffer) { glDeleteFramebuffers(1, &_framebuffer); _framebuffer = 0; }
        if (_renderbuffer) { glDeleteRenderbuffers(1, &_renderbuffer); _renderbuffer = 0; }
        if ([EAGLContext currentContext] == _context) {
            [EAGLContext setCurrentContext:nil];
        }
        [_context release];
        _context = nil;
    }
    _hasValidBaseFrame = NO;
    _ready = NO;
}

@end
