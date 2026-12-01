#import "SVMedia.h"
#import <sys/stat.h>

@interface SVPair ()
- (instancetype)initWithVideo:(NSURL *)video audio:(NSURL *)audio folder:(NSURL *)folder
                     baseName:(NSString *)baseName label:(NSString *)label;
@end

@implementation SVPair
- (instancetype)initWithVideo:(NSURL *)video audio:(NSURL *)audio folder:(NSURL *)folder
                     baseName:(NSString *)baseName label:(NSString *)label {
    if ((self = [super init])) {
        _video = video; _audio = audio; _folder = folder; _baseName = [baseName copy]; _label = [label copy];
    }
    return self;
}
+ (instancetype)simpleVideo:(NSURL *)video audio:(NSURL *)audio {
    NSString *name = video.URLByDeletingPathExtension.lastPathComponent;
    return [[self alloc] initWithVideo:video audio:audio folder:video.URLByDeletingLastPathComponent
                              baseName:[name stringByAppendingString:@"-with-audio"] label:video.lastPathComponent];
}
@end

@implementation SVNotice
- (instancetype)initWithLabel:(NSString *)label key:(NSString *)key {
    if ((self = [super init])) { _label = [label copy]; _messageKey = [key copy]; }
    return self;
}
@end

@implementation SVScan {
    NSMutableArray<SVPair *> *_found;
    NSMutableArray<SVNotice *> *_skipped;
}
- (NSArray<SVPair *> *)pairs { return _found; }
- (NSArray<SVNotice *> *)notices { return _skipped; }

+ (instancetype)scanFolder:(NSURL *)root {
    SVScan *scan = [self new];
    scan->_found = [NSMutableArray array];
    scan->_skipped = [NSMutableArray array];
    [scan visit:root relative:@""];
    return scan;
}

- (void)skip:(NSString *)label reason:(NSString *)reason {
    [_skipped addObject:[[SVNotice alloc] initWithLabel:label key:reason]];
}

- (void)visit:(NSURL *)folder relative:(NSString *)relative {
    NSString *label = relative.length ? relative : folder.lastPathComponent;
    NSArray<NSURL *> *entries = [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder
                             includingPropertiesForKeys:@[] options:0 error:nil];
    if (!entries) { [self skip:label reason:@"skip.unreadable"]; return; }
    NSMutableArray<NSURL *> *directories = [NSMutableArray array];
    NSMutableArray<NSURL *> *files = [NSMutableArray array];
    for (NSURL *entry in entries) {
        NSString *name = entry.lastPathComponent;
        if ([name isEqual:@".DS_Store"]) continue;
        struct stat info;
        if (lstat(entry.fileSystemRepresentation, &info) != 0) {
            [self skip:label reason:@"skip.unreadable"]; return;
        }
        if (S_ISDIR(info.st_mode)) {
            // A concurrent merge can have a private staging directory in this topic.
            if (![name hasPrefix:@".svam-work-"]) [directories addObject:entry];
        } else {
            [files addObject:entry];
        }
    }
    if (directories.count) {
        [directories sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
            return [a.lastPathComponent localizedStandardCompare:b.lastPathComponent];
        }];
        for (NSURL *child in directories) @autoreleasepool {
            [self visit:child relative:[relative stringByAppendingPathComponent:child.lastPathComponent]];
        }
        return;
    }
    if (files.count != 2) { [self skip:label reason:@"skip.count"]; return; }

    BOOL hasVideo[2], hasAudio[2];
    for (NSUInteger i = 0; i < 2; ++i) {
        NSURL *file = files[i];
        struct stat info;
        if (![file.pathExtension.lowercaseString isEqual:@"mp4"] ||
            lstat(file.fileSystemRepresentation, &info) != 0 || !S_ISREG(info.st_mode)) {
            [self skip:label reason:@"skip.mp4"]; return;
        }
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file options:nil];
        hasVideo[i] = [asset tracksWithMediaType:AVMediaTypeVideo].count > 0;
        hasAudio[i] = [asset tracksWithMediaType:AVMediaTypeAudio].count > 0;
    }
    if (hasVideo[0] && hasVideo[1] && hasAudio[0] && hasAudio[1]) {
        [self skip:label reason:@"skip.combined"]; return;
    }
    NSInteger v = hasVideo[0] ? 0 : 1;
    NSInteger a = 1 - v;
    if (!hasVideo[v] || hasVideo[a] || !hasAudio[a]) { [self skip:label reason:@"skip.roles"]; return; }
    [_found addObject:[[SVPair alloc] initWithVideo:files[v] audio:files[a]
                           folder:folder.URLByDeletingLastPathComponent baseName:folder.lastPathComponent label:label]];
}
@end
