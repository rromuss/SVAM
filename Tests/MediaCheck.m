#import "../Sources/SVMedia.h"

// Small integration driver for the same scanner and exporter used by both AppKit modes.
int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc < 3) return 2;
        NSString *command = @(argv[1]);
        NSURL *input = [NSURL fileURLWithPath:@(argv[2])];
        NSArray<SVPair *> *pairs;
        NSMutableArray *notices = [NSMutableArray array];
        if ([command isEqual:@"simple"] && argc == 4) {
            pairs = @[[SVPair simpleVideo:input audio:[NSURL fileURLWithPath:@(argv[3])]]];
        } else if ([command isEqual:@"batch"] || [command isEqual:@"scan"]) {
            SVScan *scan = [SVScan scanFolder:input];
            pairs = scan.pairs;
            for (SVNotice *notice in scan.notices)
                [notices addObject:@[notice.label, notice.messageKey]];
        } else return 2;
        NSMutableArray *labels = [NSMutableArray array], *outputs = [NSMutableArray array];
        for (SVPair *pair in pairs) {
            [labels addObject:pair.label];
            if ([command isEqual:@"scan"]) continue;
            NSError *error = nil;
            NSURL *url = SVMerge(pair, &error);
            if (!url) { fprintf(stderr, "%s\n", error.description.UTF8String); return 1; }
            [outputs addObject:url.path];
        }
        NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"pairs":labels, @"notices":notices,
                                                                  @"outputs":outputs} options:0 error:nil];
        fwrite(json.bytes, 1, json.length, stdout);
        putchar('\n');
    }
    return 0;
}
