// JVMProbe host: starts the statically linked OpenJDK Zero VM in-process and runs Probe.main.
//
// Launch-time switches (environment variables; a Home Screen launch uses the defaults):
//   SWIFTCRAFT_HOST   sdl (default)  SDL_RunApp owns UIKit (scene delegate); the JVM runs on the main thread.
//                                    This is how the game must run: SDL video/events require the main thread.
//                     uikit-main     Our own scene app; the JVM runs on the main thread after launch.
//                     uikit          Our own scene app with a Metal view; the JVM runs on a 16 MB pthread.
//   SWIFTCRAFT_SUITE  graphics (default for sdl/uikit-main) | full (default for uikit) | game
//   SWIFTCRAFT_LWJGL_MODE  jni (default) | ffm      (game suite: taken from the launch spec)
//   SWIFTCRAFT_XMX    heap size, e.g. 3g (default 2g for game, 512m otherwise)
//   SWIFTCRAFT_JVM_EXTRA  extra JVM options separated by ';'
//   SWIFTCRAFT_VK_SHIM=1   diagnostic: report drawIndirectFirstInstance (simulator GPU lacks it); never default
// Game suite: Documents/game/{launch/*.txt, versions, libraries, assets, instance} staged by tools/stage-game.sh.
// Results: Documents/probe-result.txt (+ java-stdout.log, java-stderr.log, jvm-library.log).
#import <UIKit/UIKit.h>
#import <MetalKit/MetalKit.h>
#import <mach/mach.h>
#import <pthread.h>
#include <jni.h>

static NSMutableString *gLog;
static MTLClearColor gClear = {0.25, 0.25, 0.25, 1};
static UILabel *gLabel;
static MTKView *gView;
static uint64_t gFramesPresented;
static const char *gHost, *gSuite;

// SDL3's app entry (declared here instead of including SDL_main.h, which redefines main).
typedef int (*SDL_main_func)(int argc, char *argv[]);
extern int SDL_RunApp(int argc, char *argv[], SDL_main_func mainFunction, void *reserved);
extern void SDL_SetMainReady(void);

static NSString *DocsDir(void) {
    return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
}

static void Log(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
static void Log(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[probe] %@", s);
    NSString *snapshot;
    @synchronized (gLog) { [gLog appendFormat:@"%@\n", s]; snapshot = [gLog copy]; }
    // Written synchronously so the file survives a crash right after this line.
    [snapshot writeToFile:[DocsDir() stringByAppendingPathComponent:@"probe-result.txt"] atomically:YES
                 encoding:NSUTF8StringEncoding error:nil];
    if (gLabel) dispatch_async(dispatch_get_main_queue(), ^{ gLabel.text = snapshot; });
}

// Walk our own address space and count writable+executable or anonymous executable regions.
static void AuditMemory(NSString *when) {
    vm_address_t addr = 0; vm_size_t size = 0; natural_t depth = 0;
    int wx = 0, anonExec = 0, exec = 0;
    for (;;) {
        vm_region_submap_info_data_64_t info; mach_msg_type_number_t count = VM_REGION_SUBMAP_INFO_COUNT_64;
        kern_return_t kr = vm_region_recurse_64(mach_task_self(), &addr, &size, &depth,
                                                (vm_region_recurse_info_64_t)&info, &count);
        if (kr != KERN_SUCCESS) break;
        if (info.is_submap) { depth++; continue; }
        if (info.protection & VM_PROT_EXECUTE) {
            exec++;
            if (info.protection & VM_PROT_WRITE) wx++;
            if (info.share_mode == SM_PRIVATE && info.user_tag != 0) anonExec++;
        }
        addr += size;
    }
    Log(@"memaudit(%@): exec_regions=%d writable+exec=%d tagged_anon_exec=%d", when, exec, wx, anonExec);
}

static void JNICALL Native_report(JNIEnv *env, jclass cls, jstring msg) {
    const char *c = (*env)->GetStringUTFChars(env, msg, NULL);
    Log(@"java says: %s", c);
    (*env)->ReleaseStringUTFChars(env, msg, c);
}

static void JNICALL Native_setClearColor(JNIEnv *env, jclass cls, jfloat r, jfloat g, jfloat b) {
    Log(@"native setClearColor(%.2f, %.2f, %.2f) called from Java", r, g, b);
    if (gView) dispatch_async(dispatch_get_main_queue(), ^{ gClear = MTLClearColorMake(r, g, b, 1); [gView draw]; });
}

static NSArray<NSString *> *ReadLines(NSString *path) {
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    if (!text) return nil;
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *l in [text componentsSeparatedByString:@"\n"]) if (l.length) [lines addObject:l];
    return lines;
}

// Creates the VM on the calling thread and runs Probe.main. Returns when Java returns.
static void RunJava(void) {
    Log(@"host=%s suite=%s thread: main=%d stack=%zu KB", gHost, gSuite, pthread_main_np(),
        pthread_get_stacksize_np(pthread_self()) / 1024);
    AuditMemory(@"before-jvm");
    NSString *bundle = NSBundle.mainBundle.bundlePath;
    NSString *frameworks = NSBundle.mainBundle.privateFrameworksPath;
    NSString *docs = DocsDir();
    BOOL game = strcmp(gSuite, "game") == 0;
    NSMutableArray<NSString *> *o = [NSMutableArray array];

    // Class path: the probe's own classes, plus either the game's class path or the bundled LWJGL jars.
    NSMutableArray *cpParts = [NSMutableArray arrayWithObject:[bundle stringByAppendingPathComponent:@"classes"]];
    NSString *gameRoot = [docs stringByAppendingPathComponent:@"game"];
    if (game) {
        NSArray *cp = ReadLines([gameRoot stringByAppendingPathComponent:@"launch/classpath.txt"]);
        if (!cp) { Log(@"game: missing %@/launch/classpath.txt (stage the game first)", gameRoot); Log(@"PROBE COMPLETE"); return; }
        for (NSString *rel in cp) [cpParts addObject:[gameRoot stringByAppendingPathComponent:rel]];
        for (NSString *a in ReadLines([gameRoot stringByAppendingPathComponent:@"launch/jvm-args.txt"]))
            [o addObject:[a stringByReplacingOccurrencesOfString:@"${root}" withString:gameRoot]];
        [o addObject:[@"-Dswiftcraft.game.root=" stringByAppendingString:gameRoot]];
        // Like the official launcher: the game runs with its game directory as the working directory
        // (log4j writes logs/latest.log relative to it; an iOS app otherwise starts in "/").
        NSString *instance = [gameRoot stringByAppendingPathComponent:@"instance"];
        [[NSFileManager defaultManager] createDirectoryAtPath:instance withIntermediateDirectories:YES attributes:nil error:nil];
        chdir(instance.fileSystemRepresentation);
        Log(@"game: %lu class path entries, %lu jvm args from launch spec", (unsigned long)cp.count, (unsigned long)o.count);
    } else {
        for (NSString *jar in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[bundle stringByAppendingPathComponent:@"jars"] error:nil])
            [cpParts addObject:[[bundle stringByAppendingPathComponent:@"jars"] stringByAppendingPathComponent:jar]];
        // LWJGL downcall mode: "jni" (default) ignores multi-release jar entries so LWJGL uses its JNI dispatch
        // classes (71 ns/call on device); "ffm" keeps LWJGL's Java 25+ java.lang.foreign path (~9 us/call).
        const char *mode = getenv("SWIFTCRAFT_LWJGL_MODE") ?: "jni";
        BOOL jniMode = strcmp(mode, "ffm") != 0;
        [o addObject:[NSString stringWithFormat:@"-Dswiftcraft.lwjgl.mode=%s", jniMode ? "jni" : "ffm"]];
        [o addObject:jniMode ? @"-Djdk.util.jar.enableMultiRelease=false" : @"-Djdk.util.jar.enableMultiRelease=true"];
        [o addObject:@"--enable-native-access=ALL-UNNAMED"];
        [o addObject:@"-Dorg.lwjgl.system.allocator=system"];  // no jemalloc on iOS
        [o addObject:@"-Djava.awt.headless=true"];             // no AWT natives on iOS
    }
    [o addObject:[@"-Djava.class.path=" stringByAppendingString:[cpParts componentsJoinedByString:@":"]]];

    // Native libraries LWJGL opens by absolute path: signed frameworks inside the app bundle.
    NSDictionary *libs = @{ @"sdl": @"SDL3", @"vulkan": @"MoltenVK", @"shaderc": @"shaderc", @"spvc": @"spirv_cross",
                            @"freetype": @"freetype", @"openal": @"openal" };
    for (NSString *k in libs) {
        if ([k isEqualToString:@"vulkan"] && getenv("SWIFTCRAFT_VK_SHIM") && strcmp(getenv("SWIFTCRAFT_VK_SHIM"), "1") == 0) {
            // Diagnostic: route LWJGL's Vulkan through the feature-reporting shim (see native/vkshim/vkshim.c).
            setenv("SWIFTCRAFT_VK_REAL", [NSString stringWithFormat:@"%@/MoltenVK.framework/MoltenVK", frameworks].UTF8String, 1);
            [o addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.vulkan.libname=%@/VkShim.framework/VkShim", frameworks]];
            Log(@"vulkan: DIAGNOSTIC SHIM enabled (drawIndirectFirstInstance forced on)");
            continue;
        }
        [o addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.%@.libname=%@/%@.framework/%@", k, frameworks, libs[k], libs[k]]];
    }
    // Minecraft's NativeLibrariesBootstrap opens OpenGL even with the Vulkan backend; iOS has no OpenGL.framework.
    [o addObject:@"-Dorg.lwjgl.opengl.libname=/System/Library/Frameworks/OpenGLES.framework/OpenGLES"];
    [o addObject:[@"-Dswiftcraft.frameworks=" stringByAppendingString:frameworks]];
    [o addObject:[@"-Dswiftcraft.docs=" stringByAppendingString:docs]];
    [o addObject:[NSString stringWithFormat:@"-Dswiftcraft.suite=%s", gSuite]];
    [o addObject:[NSString stringWithFormat:@"-Dswiftcraft.host=%s", gHost]];
    BOOL sdlVideo = strcmp(gHost, "uikit") != 0;  // SDL video only where Java runs on the main thread
    [o addObject:sdlVideo ? @"-Dswiftcraft.sdl.video=true" : @"-Dswiftcraft.sdl.video=false"];
    [o addObject:[NSString stringWithFormat:@"-Xlog:library=info:file=%@/jvm-library.log", docs]];
    [o addObject:@"-Dorg.lwjgl.util.Debug=true"];
    [o addObject:@"-Dorg.lwjgl.util.DebugLoader=true"];
    const char *xmx = getenv("SWIFTCRAFT_XMX");
    [o addObject:[NSString stringWithFormat:@"-Xmx%s", xmx ?: (game ? "2g" : "512m")]];
    [o addObject:@"-XX:-UsePerfData"];
    [o addObject:@"-Xshare:off"];
    const char *extra = getenv("SWIFTCRAFT_JVM_EXTRA");  // ';'-separated extra JVM options for experiments
    if (extra) for (NSString *e in [@(extra) componentsSeparatedByString:@";"]) if (e.length) [o addObject:e];

    JavaVMOption *opts = calloc(o.count, sizeof *opts);
    for (NSUInteger i = 0; i < o.count; i++) opts[i].optionString = strdup(o[i].UTF8String);
    [[o componentsJoinedByString:@"\n"] writeToFile:[docs stringByAppendingPathComponent:@"jvm-options.txt"] atomically:YES
                                           encoding:NSUTF8StringEncoding error:nil];
    JavaVMInitArgs args = { .version = JNI_VERSION_21, .nOptions = (jint)o.count, .options = opts,
                            .ignoreUnrecognized = JNI_FALSE };
    JavaVM *vm; JNIEnv *env;
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    jint rc = JNI_CreateJavaVM(&vm, (void **)&env, &args);
    Log(@"JNI_CreateJavaVM rc=%d in %.0f ms (%lu options)", rc, (CFAbsoluteTimeGetCurrent() - t0) * 1000, (unsigned long)o.count);
    if (rc != JNI_OK) { Log(@"PROBE COMPLETE"); return; }

    jclass cls = (*env)->FindClass(env, "Probe");
    if (!cls) { (*env)->ExceptionDescribe(env); Log(@"FindClass(Probe) failed"); Log(@"PROBE COMPLETE"); return; }
    JNINativeMethod natives[] = {
        { "nativeReport", "(Ljava/lang/String;)V", (void *)Native_report },
        { "nativeSetClearColor", "(FFF)V", (void *)Native_setClearColor },
    };
    (*env)->RegisterNatives(env, cls, natives, 2);
    jmethodID mainId = (*env)->GetStaticMethodID(env, cls, "main", "([Ljava/lang/String;)V");
    jobjectArray empty = (*env)->NewObjectArray(env, 0, (*env)->FindClass(env, "java/lang/String"), NULL);
    t0 = CFAbsoluteTimeGetCurrent();
    (*env)->CallStaticVoidMethod(env, cls, mainId, empty);
    if ((*env)->ExceptionCheck(env)) { (*env)->ExceptionDescribe(env); Log(@"Probe.main threw"); }
    Log(@"Probe.main returned in %.0f ms", (CFAbsoluteTimeGetCurrent() - t0) * 1000);
    AuditMemory(@"after-java");
    Log(@"frames rendered by host Metal view: %llu", gFramesPresented);
    Log(@"PROBE COMPLETE");
}

static void *JVMThread(void *arg) { RunJava(); return NULL; }

// ---- host "sdl": SDL owns the app; this runs on the main thread after UIKit has launched ----
static int SDLMain(int argc, char *argv[]) {
    RunJava();
    return 0;
}

// ---- hosts "uikit" and "uikit-main": our own scene-based app ----
@interface Renderer : NSObject <MTKViewDelegate>
@property(nonatomic) id<MTLCommandQueue> queue;
@end
@implementation Renderer
- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {}
- (void)drawInMTKView:(MTKView *)view {
    view.clearColor = gClear;
    MTLRenderPassDescriptor *rp = view.currentRenderPassDescriptor;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    if (!rp || !drawable) return;
    id<MTLCommandBuffer> cb = [self.queue commandBuffer];
    [[cb renderCommandEncoderWithDescriptor:rp] endEncoding];
    [cb addCompletedHandler:^(id<MTLCommandBuffer> b) { if (b.status == MTLCommandBufferStatusCompleted) gFramesPresented++; }];
    [cb presentDrawable:drawable];
    [cb commit];
}
@end

@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property(nonatomic) UIWindow *window;
@property(nonatomic) Renderer *renderer;
@end
@implementation SceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)opts {
    static BOOL started;
    UIWindowScene *ws = (UIWindowScene *)scene;
    self.window = [[UIWindow alloc] initWithWindowScene:ws];
    UIViewController *vc = [UIViewController new];
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    gView = [[MTKView alloc] initWithFrame:self.window.bounds device:dev];
    gView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    gView.enableSetNeedsDisplay = YES; gView.paused = YES;
    self.renderer = [Renderer new]; self.renderer.queue = [dev newCommandQueue];
    gView.delegate = self.renderer;
    vc.view = gView;
    gLabel = [[UILabel alloc] initWithFrame:CGRectInset(self.window.bounds, 16, 60)];
    gLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    gLabel.numberOfLines = 0; gLabel.textColor = UIColor.whiteColor;
    gLabel.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    [gView addSubview:gLabel];
    self.window.rootViewController = vc;
    [self.window makeKeyAndVisible];
    if (started) return;  // one VM per process
    started = YES;
    Log(@"device=%@ iOS=%@ metal=%@", UIDevice.currentDevice.model, UIDevice.currentDevice.systemVersion, dev.name);

    if (strcmp(gHost, "uikit-main") == 0) {
        // Let this scene finish connecting, then run Java on the main thread (SDL pumps the run loop from Java).
        dispatch_async(dispatch_get_main_queue(), ^{ SDL_SetMainReady(); RunJava(); });
    } else {
        pthread_attr_t attr; pthread_attr_init(&attr);
        pthread_attr_setstacksize(&attr, 16 << 20);
        pthread_t t; pthread_create(&t, &attr, JVMThread, NULL);
    }
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts { return YES; }
- (UISceneConfiguration *)application:(UIApplication *)app configurationForConnectingSceneSession:(UISceneSession *)s
                              options:(UISceneConnectionOptions *)o {
    UISceneConfiguration *c = [UISceneConfiguration configurationWithName:@"Default" sessionRole:s.role];
    c.delegateClass = SceneDelegate.class;
    return c;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        gLog = [NSMutableString new];
        gHost = getenv("SWIFTCRAFT_HOST") ?: "sdl";
        gSuite = getenv("SWIFTCRAFT_SUITE") ?: (strcmp(gHost, "uikit") == 0 ? "full" : "graphics");
        // Fresh logs for this run.
        for (NSString *f in @[@"probe-result.txt", @"java-stdout.log", @"java-stderr.log", @"jvm-library.log", @"game-threads.txt"])
            [[NSFileManager defaultManager] removeItemAtPath:[DocsDir() stringByAppendingPathComponent:f] error:nil];
        // Native stdout/stderr (MoltenVK, SDL, JVM crash output) to files the runner collects.
        freopen([DocsDir() stringByAppendingPathComponent:@"native-stderr.log"].fileSystemRepresentation, "w", stderr);
        freopen([DocsDir() stringByAppendingPathComponent:@"native-stdout.log"].fileSystemRepresentation, "w", stdout);
        setvbuf(stderr, NULL, _IONBF, 0);
        // MoltenVK: log warnings and errors (2), or everything with SWIFTCRAFT_MVK_LOG=4.
        setenv("MVK_CONFIG_LOG_LEVEL", getenv("SWIFTCRAFT_MVK_LOG") ?: "2", 0);
        Log(@"launch: host=%s suite=%s", gHost, gSuite);
        if (strcmp(gHost, "sdl") == 0) return SDL_RunApp(argc, argv, SDLMain, NULL);
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
    }
}
