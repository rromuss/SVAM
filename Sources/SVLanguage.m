#import "SVLanguage.h"

NSString *SVLanguage(void) {
    NSString *choice = [NSUserDefaults.standardUserDefaults stringForKey:@"SVAMLanguage"];
    if ([choice isEqual:@"ru"] || [choice isEqual:@"en"]) return choice;
    return [NSLocale.preferredLanguages.firstObject.lowercaseString hasPrefix:@"ru"] ? @"ru" : @"en";
}

void SVSetLanguage(NSString *language) {
    if ([language isEqual:@"ru"] || [language isEqual:@"en"])
        [NSUserDefaults.standardUserDefaults setObject:language forKey:@"SVAMLanguage"];
}

NSString *SVText(NSString *key) {
    NSString *path = [NSBundle.mainBundle pathForResource:SVLanguage() ofType:@"lproj"];
    NSBundle *bundle = path ? [NSBundle bundleWithPath:path] : nil;
    return [bundle localizedStringForKey:key value:key table:nil] ?: key;
}
