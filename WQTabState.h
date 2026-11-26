// WQ Files — GPL-3.0-or-later. Stable browser locations, without container UUIDs.
#import <Foundation/Foundation.h>

static inline NSArray<NSString *> *WQTabContainerRoots(void)
{
    return @[@"/private/var/mobile/Containers/Data/Application", @"/private/var/mobile/Containers/Data/PluginKitPlugin",
        @"/private/var/mobile/Containers/Shared/AppGroup", @"/private/var/mobile/Containers/Data/InternalDaemon",
        @"/private/var/containers/Data/System", @"/private/var/containers/Shared/SystemGroup",
        @"/private/var/containers/Bundle/Application"];
}

static inline BOOL WQTabRelativePathValid(id path)
{
    if (![path isKindOfClass:NSString.class] || [path hasPrefix:@"/"] || [path rangeOfString:@"\0"].location != NSNotFound) return NO;
    for (NSString *part in [path componentsSeparatedByString:@"/"])
        if ([part isEqual:@".."] || [part isEqual:@"."]) return NO;
    return YES;
}

static inline NSDictionary *WQTabSaveLocation(NSString *path, NSString *home, NSString *(^identifier)(NSString *))
{
    if ([path isEqual:home] || [path hasPrefix:[home stringByAppendingString:@"/"]])
        return @{@"kind": @"home", @"relative": path.length == home.length ? @"" : [path substringFromIndex:home.length + 1]};
    for (NSString *base in WQTabContainerRoots()) {
        NSString *prefix = [base stringByAppendingString:@"/"];
        if (![path hasPrefix:prefix]) continue;
        NSString *tail = [path substringFromIndex:prefix.length];
        NSString *container = [base stringByAppendingPathComponent:tail.pathComponents.firstObject];
        NSString *ident = identifier(container);
        if (!ident.length) return nil; // Never persist an unidentified UUID as an absolute path.
        NSString *relative = path.length == container.length ? @"" : [path substringFromIndex:container.length + 1];
        return @{@"kind": @"container", @"base": base, @"identifier": ident, @"relative": relative};
    }
    return @{@"kind": @"absolute", @"path": path};
}

static inline NSString *WQTabRestoreLocation(NSDictionary *saved, NSString *home, NSArray<NSString *> *containers,
    NSString *(^identifier)(NSString *), BOOL (^isDirectory)(NSString *))
{
    if (![saved isKindOfClass:NSDictionary.class]) return nil;
    NSString *kind = saved[@"kind"], *path = nil;
    if ([kind isEqual:@"home"] && WQTabRelativePathValid(saved[@"relative"]))
        path = [home stringByAppendingPathComponent:saved[@"relative"]];
    else if ([kind isEqual:@"container"] && WQTabRelativePathValid(saved[@"relative"]) &&
             [WQTabContainerRoots() containsObject:saved[@"base"]] && [saved[@"identifier"] isKindOfClass:NSString.class]) {
        for (NSString *candidate in containers) {
            if (![candidate.stringByDeletingLastPathComponent isEqual:saved[@"base"]] ||
                ![identifier(candidate) isEqual:saved[@"identifier"]]) continue;
            if (path) return nil; // Ambiguous identifiers must never guess a container.
            path = [candidate stringByAppendingPathComponent:saved[@"relative"]];
        }
    } else if ([kind isEqual:@"absolute"] && [saved[@"path"] isKindOfClass:NSString.class]) {
        path = saved[@"path"];
        if (![path hasPrefix:@"/"] || [path rangeOfString:@"\0"].location != NSNotFound ||
            !WQTabRelativePathValid([path substringFromIndex:1])) return nil;
        for (NSString *base in WQTabContainerRoots())
            if ([path hasPrefix:[base stringByAppendingString:@"/"]]) return nil;
    }
    return path && isDirectory(path) ? path : nil;
}
