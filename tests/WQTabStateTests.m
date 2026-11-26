#import "../WQTabState.h"
#include <stdlib.h>
static void check(BOOL ok, NSString *message) { if (!ok) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); } }
int main(void)
{
    @autoreleasepool {
        NSString *base = WQTabContainerRoots().firstObject;
        NSString *old = [base stringByAppendingPathComponent:@"OLD-UUID"];
        NSString *current = [base stringByAppendingPathComponent:@"NEW-UUID"];
        NSString *(^label)(NSString *) = ^NSString *(NSString *__unused path) { return @"com.example.app"; };
        NSDictionary *saved = WQTabSaveLocation([old stringByAppendingPathComponent:@"Documents/Art"], @"/home/old", label);
        check(![saved.description containsString:@"OLD-UUID"], @"container UUID is never serialized");
        NSString *restored = WQTabRestoreLocation(saved, @"/home/new", @[current], label, ^BOOL(NSString *__unused p) { return YES; });
        check([restored isEqual:[current stringByAppendingPathComponent:@"Documents/Art"]], @"reinstall resolves the new UUID by identifier");
        check(!WQTabRestoreLocation(saved, @"/home/new", @[], label, ^BOOL(NSString *__unused p) { return YES; }), @"uninstalled container is not restored");
        check(!WQTabRestoreLocation(saved, @"/home/new", @[current, old], label, ^BOOL(NSString *__unused p) { return YES; }), @"ambiguous identity is refused");
        check(!WQTabRestoreLocation(saved, @"/home/new", @[current], label, ^BOOL(NSString *__unused p) { return NO; }), @"missing directory is dropped");
        check(!WQTabSaveLocation(old, @"/home/old", ^NSString *(NSString *__unused p) { return nil; }), @"unknown container UUID is not persisted");
        saved = WQTabSaveLocation(@"/home/old/Documents/Sub", @"/home/old", label);
        check([WQTabRestoreLocation(saved, @"/home/new", @[], label, ^BOOL(NSString *__unused p) { return YES; }) isEqual:@"/home/new/Documents/Sub"], @"own app home is relative across reinstall");
        saved = @{@"kind": @"absolute", @"path": [old stringByAppendingPathComponent:@"Documents"]};
        check(!WQTabRestoreLocation(saved, @"/home/new", @[current], label, ^BOOL(NSString *__unused p) { return YES; }), @"legacy absolute UUID cannot be resurrected");
        for (id relative in @[@"../outside", @"a/../../outside", @"/absolute", @".", @42]) {
            check(!WQTabRestoreLocation(@{@"kind": @"home", @"relative": relative}, @"/home/new", @[], label,
                ^BOOL(NSString *__unused p) { return YES; }), @"malformed relative location is refused");
        }
        saved = WQTabSaveLocation(@"/ordinary/folder", @"/home/old", label);
        check([WQTabRestoreLocation(saved, @"/home/new", @[], label, ^BOOL(NSString *__unused p) { return YES; }) isEqual:@"/ordinary/folder"], @"ordinary absolute paths survive");
        printf("WQTabStateTests: PASS\n");
    }
    return 0;
}
