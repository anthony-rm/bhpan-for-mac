#import <Cocoa/Cocoa.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

// Compiles Template v.7.0 SVG symbol templates into an Assets.car using the
// asset-catalog engine shipped with macOS (CoreThemeDefinition), so custom
// Finder sidebar icons work on machines with only Command Line Tools.
// Usage: carcompile <workdir> <out.car> <symbol-name> <template.svg>
int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc < 5) {
            fprintf(stderr, "usage: carcompile <workdir> <out.car> <symbol-name> <template.svg>\n");
            return 2;
        }
        if (!dlopen("/System/Library/PrivateFrameworks/CoreThemeDefinition.framework/CoreThemeDefinition", RTLD_NOW)) {
            fprintf(stderr, "CoreThemeDefinition unavailable\n");
            return 2;
        }
        Class CTD = objc_getClass("CoreThemeDocument");
        Class INFO = objc_getClass("TDNamedAssetImportInfo");
        Class READER = objc_getClass("TDVectorGlyphReader");
        Class DIST = objc_getClass("TDDistiller");
        if (!CTD || !INFO || !READER || !DIST) {
            fprintf(stderr, "asset catalog engine classes missing\n");
            return 2;
        }

        NSString *work = @(argv[1]);
        NSString *outCar = @(argv[2]);
        NSString *symbol = @(argv[3]);
        NSURL *templateURL = [NSURL fileURLWithPath:@(argv[4])];

        NSError *err = nil;
        id reader = ((id (*)(id, SEL, id, long long, NSError **))objc_msgSend)(
            READER, @selector(vectorGlyphReaderWithURL:platform:error:), templateURL, 0LL, &err);
        if (reader == nil) {
            fprintf(stderr, "template validation failed: %s\n", err.localizedDescription.UTF8String);
            return 4;
        }
        if ([reader respondsToSelector:@selector(canDrawWithWeight:size:)]) {
            BOOL drawable = ((BOOL (*)(id, SEL, long long, long long))objc_msgSend)(
                reader, @selector(canDrawWithWeight:size:), 4LL, 2LL);
            if (!drawable) {
                fprintf(stderr, "template has no drawable regular-weight geometry\n");
                return 4;
            }
        }

        [[NSFileManager defaultManager] createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:nil];
        [[NSFileManager defaultManager] createDirectoryAtPath:outCar.stringByDeletingLastPathComponent
                                  withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *cotd = [NSURL fileURLWithPath:[work stringByAppendingPathComponent:@"Build.cotd"]];

        id doc = ((id (*)(id, SEL, id, long long, NSError **))objc_msgSend)(
            CTD, @selector(createConfiguredDocumentAtURL:targetPlatform:error:), cotd, 0LL, &err);
        if (!doc) {
            fprintf(stderr, "document creation failed: %s\n", err.localizedDescription.UTF8String);
            return 3;
        }
        ((void (*)(id, SEL, id))objc_msgSend)(doc, @selector(setMinimumDeploymentVersion:), @"13.0");

        id info = ((id (*)(id, SEL))objc_msgSend)([INFO alloc], @selector(init));
        ((void (*)(id, SEL, id))objc_msgSend)(info, @selector(setName:), symbol);
        ((void (*)(id, SEL, id))objc_msgSend)(info, @selector(setFileURL:), templateURL);
        ((void (*)(id, SEL, long long))objc_msgSend)(info, @selector(setRenditionType:), 1017LL);
        ((void (*)(id, SEL, unsigned long long))objc_msgSend)(info, @selector(setScaleFactor:), 1ULL);
        ((void (*)(id, SEL, long long))objc_msgSend)(info, @selector(setIdiom:), 0LL);
        if ([info respondsToSelector:@selector(setVectorGlyphRenderingMode:)]) {
            ((void (*)(id, SEL, long long))objc_msgSend)(info, @selector(setVectorGlyphRenderingMode:), 0LL);
        }

        __block BOOL importDone = NO;
        __block BOOL importOK = NO;
        void (^ich)(BOOL) = ^(BOOL ok) { importOK = ok; importDone = YES; };
        ((void (*)(id, SEL, id, BOOL, id))objc_msgSend)(
            doc, @selector(importNamedAssetsWithImportInfos:referenceFiles:completionHandler:),
            @[info], NO, ich);
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:60];
        while (!importDone && [deadline timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        if (!importDone || !importOK) {
            fprintf(stderr, "asset import failed\n");
            return 5;
        }

        id dist = ((id (*)(id, SEL, id, id, id))objc_msgSend)([DIST alloc],
            @selector(initWithDocument:outputPath:versionString:), doc, outCar, @"bhpan");
        if (!dist) {
            fprintf(stderr, "distiller creation failed\n");
            return 5;
        }
        ((void (*)(id, SEL, id))objc_msgSend)(dist, @selector(setDeploymentPlatform:), @"macosx");
        ((void (*)(id, SEL, id))objc_msgSend)(dist, @selector(setDeploymentPlatformVersion:), @"13.0");
        if ([dist respondsToSelector:@selector(setAuthoringTool:)]) {
            ((void (*)(id, SEL, id))objc_msgSend)(dist, @selector(setAuthoringTool:), @"bhpan");
        }

        __block BOOL distDone = NO;
        void (^dch)(BOOL) = ^(BOOL ok) { (void)ok; distDone = YES; };
        ((void (*)(id, SEL, id))objc_msgSend)(dist, @selector(saveAndDistillWithCompletionHandler:), dch);
        deadline = [NSDate dateWithTimeIntervalSinceNow:120];
        while (!distDone && [deadline timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        BOOL ok = ((BOOL (*)(id, SEL))objc_msgSend)(dist, @selector(isSuccessful));
        if (!ok) {
            NSString *detail = @"unknown error";
            if ([dist respondsToSelector:@selector(accumulatedErrorDescription)]) {
                detail = ((id (*)(id, SEL))objc_msgSend)(dist, @selector(accumulatedErrorDescription)) ?: detail;
            }
            fprintf(stderr, "distill failed: %s\n", detail.UTF8String);
            return 5;
        }
        return 0;
    }
}
