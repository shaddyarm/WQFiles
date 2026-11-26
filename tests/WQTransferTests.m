// Disposable fixtures only. GPL-3.0-or-later.
#define WQ_ACCESS_TESTING 1
#import "../WQAccess.m"
#include <stdlib.h>
SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator) { (void)allocator; return NULL; }
CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error)
{ (void)task; (void)entitlement; (void)error; return NULL; }
static void check(BOOL ok, NSString *message) { if (!ok) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); } }
static void mkdirs(NSString *path) { check([NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil], @"mkdir fixture"); }
static void put(NSString *path, NSString *value) { mkdirs(path.stringByDeletingLastPathComponent); check([[value dataUsingEncoding:NSUTF8StringEncoding] writeToFile:path atomically:YES], @"write fixture"); }
static BOOL has(NSString *path, NSString *value) { return [[NSData dataWithContentsOfFile:path] isEqual:[value dataUsingEncoding:NSUTF8StringEncoding]]; }
static WQTransferReport *transfer(NSString *src, NSString *dst, BOOL moving, WQTransferChoice choice, WQScanCancellation *stop)
{
    WQTransferReport *report = [WQTransferReport new];
    wq_transfer_item(src, dst, moving, wq_item_identity(src), stop,
        ^WQTransferChoice(NSString *__unused path, BOOL __unused directory) { return choice; },
        ^(NSUInteger __unused p, NSUInteger __unused c, NSUInteger __unused s, NSString *__unused path) {}, report);
    return report;
}
int main(void)
{
    @autoreleasepool {
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *base = [WQCanonicalVarPath(NSTemporaryDirectory().stringByResolvingSymlinksInPath)
            stringByAppendingPathComponent:[@"WQTransferTests-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        mkdirs(base); wq_test_backup_root = [base stringByAppendingPathComponent:@"Backups"];
        @try {
            NSString *src = [base stringByAppendingPathComponent:@"source/Documents"];
            NSString *dst = [base stringByAppendingPathComponent:@"destination/Documents"];
            put([src stringByAppendingPathComponent:@"Art/h/deeper/file.unity3d"], @"new");
            put([src stringByAppendingPathComponent:@"Art/z/file3.unity3d"], @"added");
            put([src stringByAppendingPathComponent:@"UI/icon.png"], @"icon");
            put([dst stringByAppendingPathComponent:@"Art/h/deeper/file.unity3d"], @"old");
            put([dst stringByAppendingPathComponent:@"Art/h/deeper/keep.unity3d"], @"keep");
            put([dst stringByAppendingPathComponent:@"destination-only/file4"], @"keep4");
            NSDictionary *folderID = wq_item_identity(dst);
            WQTransferReport *r = transfer(src, dst, NO, WQTransferMergeReplace, [WQScanCancellation new]);
            check(!r.failed && r.copied == 3, @"recursive merge counts all files");
            check([folderID isEqual:wq_item_identity(dst)], @"merge preserves the destination directory inode");
            check(has([dst stringByAppendingPathComponent:@"Art/h/deeper/file.unity3d"], @"new"), @"matching file replaced");
            check(has([dst stringByAppendingPathComponent:@"Art/h/deeper/keep.unity3d"], @"keep") && has([dst stringByAppendingPathComponent:@"destination-only/file4"], @"keep4"), @"destination-only files survive at every depth");
            check(has([dst stringByAppendingPathComponent:@"UI/icon.png"], @"icon"), @"missing directories created");
            check(has([src stringByAppendingPathComponent:@"UI/icon.png"], @"icon"), @"copy preserves source");
            check([fm contentsOfDirectoryAtPath:wq_test_backup_root error:nil].count > 0, @"replacements retain WQ backups");

            NSString *skip = [base stringByAppendingPathComponent:@"skip"];
            put([skip stringByAppendingPathComponent:@"UI/icon.png"], @"skip source");
            put([skip stringByAppendingPathComponent:@"UI/added"], @"move me");
            r = transfer(skip, dst, YES, WQTransferMergeSkip, [WQScanCancellation new]);
            check(!r.failed && r.skipped == 1 && r.copied == 1, @"merge-skip counts skipped and moved files");
            check(has([skip stringByAppendingPathComponent:@"UI/icon.png"], @"skip source") && has([dst stringByAppendingPathComponent:@"UI/icon.png"], @"icon"), @"skipped move source and target preserved");
            check(![fm fileExistsAtPath:[skip stringByAppendingPathComponent:@"UI/added"]] && has([dst stringByAppendingPathComponent:@"UI/added"], @"move me"), @"successful move removes only committed source");

            NSString *conflict = [base stringByAppendingPathComponent:@"conflict"];
            put([conflict stringByAppendingPathComponent:@"UI"], @"file against folder");
            put([conflict stringByAppendingPathComponent:@"good"], @"partial success");
            r = transfer(conflict, dst, YES, WQTransferMergeReplace, [WQScanCancellation new]);
            check(r.failed == 1 && r.errors.count == 1 && r.copied == 1, @"partial operation reports a type conflict and continues siblings");
            check(has([conflict stringByAppendingPathComponent:@"UI"], @"file against folder") && has([dst stringByAppendingPathComponent:@"UI/icon.png"], @"icon"), @"type conflict deletes neither object");

            NSString *cancel = [base stringByAppendingPathComponent:@"cancel"];
            put([cancel stringByAppendingPathComponent:@"a"], @"a"); put([cancel stringByAppendingPathComponent:@"b"], @"b");
            WQScanCancellation *stop = [WQScanCancellation new];
            wq_test_tree_hook = ^(NSString *stage, NSString *path) {
                if ([stage isEqual:@"transferCommitted"]) { check([fm fileExistsAtPath:path], @"source exists until target commit"); [stop cancel]; }
            };
            r = transfer(cancel, [base stringByAppendingPathComponent:@"cancel-target"], YES, WQTransferMergeReplace, stop);
            wq_test_tree_hook = nil;
            check(r.cancelled && r.copied == 1 && [fm contentsOfDirectoryAtPath:cancel error:nil].count == 2, @"cancellation keeps unfinished sources and committed destination");

            NSString *changing = [base stringByAppendingPathComponent:@"changing"];
            put(changing, @"selected");
            wq_test_tree_hook = ^(NSString *stage, NSString *path) { if ([stage isEqual:@"transferBeforeRemove"] && [path isEqual:changing]) put(path, @"changed after write"); };
            r = transfer(changing, [base stringByAppendingPathComponent:@"changing-target"], YES, WQTransferMergeReplace, [WQScanCancellation new]);
            wq_test_tree_hook = nil;
            check(r.failed == 1 && has(changing, @"changed after write"), @"move never deletes a changed source after committing old bytes");

            NSString *failedSource = [base stringByAppendingPathComponent:@"failed-source"];
            NSString *failedTarget = [base stringByAppendingPathComponent:@"failed-target"];
            put(failedSource, @"replacement"); put(failedTarget, @"original");
            wq_test_stream_hook = ^(NSString *stage, NSString *path) { if ([stage isEqual:@"ready"] && [path isEqual:failedSource]) put(path, @"changed during write"); };
            r = transfer(failedSource, failedTarget, YES, WQTransferMergeReplace, [WQScanCancellation new]);
            wq_test_stream_hook = nil;
            check(r.failed == 1 && has(failedTarget, @"original") && [fm fileExistsAtPath:failedSource], @"failed replacement rolls back target and retains source");

            NSString *deep = [base stringByAppendingPathComponent:@"deep"], *deepFile = deep;
            for (NSUInteger i = 0; i < 80; i++) deepFile = [deepFile stringByAppendingPathComponent:@"d"];
            put([deepFile stringByAppendingPathComponent:@"leaf"], @"deep");
            r = transfer(deep, [base stringByAppendingPathComponent:@"deep-target"], NO, WQTransferMergeReplace, [WQScanCancellation new]);
            check(!r.failed && r.copied == 1, @"iterative walk handles 80 levels without recursive call depth");
            check(transfer(src, [src stringByAppendingPathComponent:@"inside"], NO, WQTransferMergeReplace, [WQScanCancellation new]).failed == 1, @"self/descendant transfer refused");
            NSString *linkPath = [base stringByAppendingPathComponent:@"link"];
            check(symlink(src.fileSystemRepresentation, linkPath.fileSystemRepresentation) == 0, @"symlink fixture");
            check(transfer(linkPath, [base stringByAppendingPathComponent:@"link-target"], NO, WQTransferMergeReplace, [WQScanCancellation new]).failed == 1, @"symlink sources are not followed");
            stop = [WQScanCancellation new]; r = transfer(src, dst, NO, WQTransferCancel, stop);
            check(r.cancelled && !r.copied, @"cancel at conflict performs no mutation");

            NSString *atomicSource = [base stringByAppendingPathComponent:@"atomic-source/Folder"];
            NSString *atomicTarget = [base stringByAppendingPathComponent:@"atomic-target/Folder"];
            put([atomicSource stringByAppendingPathComponent:@"file"], @"fast move");
            mkdirs(atomicTarget.stringByDeletingLastPathComponent);
            NSDictionary *atomicID = wq_item_identity(atomicSource);
            r = transfer(atomicSource, atomicTarget, YES, WQTransferMergeReplace, [WQScanCancellation new]);
            check(!r.failed && r.movedFolders == 1 && [atomicID isEqual:wq_item_identity(atomicTarget)], @"ordinary directory moves keep WQ's atomic rename fast path");

            NSString *replaceSource = [base stringByAppendingPathComponent:@"replace-source"];
            NSString *replaceTarget = [base stringByAppendingPathComponent:@"replace-target"];
            put([replaceSource stringByAppendingPathComponent:@"new"], @"new");
            put([replaceTarget stringByAppendingPathComponent:@"old"], @"old");
            r = transfer(replaceSource, replaceTarget, NO, WQTransferReplaceFolder, [WQScanCancellation new]);
            check(!r.failed && has([replaceTarget stringByAppendingPathComponent:@"new"], @"new") && ![fm fileExistsAtPath:[replaceTarget stringByAppendingPathComponent:@"old"]], @"explicit Replace Folder is distinct from merge");
            NSString *wrongType = [base stringByAppendingPathComponent:@"wrong-type"];
            put(wrongType, @"existing file");
            r = transfer(replaceSource, wrongType, NO, WQTransferReplaceFolder, [WQScanCancellation new]);
            check(r.failed == 1 && has(wrongType, @"existing file"), @"even explicit Replace Folder refuses file/directory type conflicts");

            NSString *many = [base stringByAppendingPathComponent:@"many"];
            for (NSUInteger i = 0; i < 3000; i++) @autoreleasepool {
                put([many stringByAppendingPathComponent:[NSString stringWithFormat:@"%lu/f%lu", (unsigned long)(i % 30), (unsigned long)i]], @"fixture");
            }
            NSTimeInterval started = NSDate.date.timeIntervalSinceReferenceDate;
            r = transfer(many, [base stringByAppendingPathComponent:@"many-target"], NO, WQTransferMergeReplace, [WQScanCancellation new]);
            check(!r.failed && r.copied == 3000, @"3000-file fixture copies every file");
            printf("3000-file copy: %.3f seconds\n", NSDate.date.timeIntervalSinceReferenceDate - started);
            NSString *large = [base stringByAppendingPathComponent:@"large"];
            int fd = open(large.fileSystemRepresentation, O_CREAT | O_WRONLY | O_EXCL, 0600);
            check(fd >= 0 && ftruncate(fd, 128 * 1024 * 1024) == 0, @"128 MiB sparse fixture"); close(fd);
            r = transfer(large, [base stringByAppendingPathComponent:@"large-target"], NO, WQTransferMergeReplace, [WQScanCancellation new]);
            struct stat st;
            check(!r.failed && wq_stat([base stringByAppendingPathComponent:@"large-target"], &st) && st.st_size == 128 * 1024 * 1024, @"large file size preserved without whole-file buffers");
            printf("WQTransferTests: PASS\n");
        } @finally {
            wq_test_tree_hook = nil; wq_test_stream_hook = nil;
            [fm removeItemAtPath:base error:nil];
        }
    }
    return 0;
}
