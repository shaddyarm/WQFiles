// Compiled only into the optional Simulator fixture app, never the device IPA.
static void WQSmokeStatus(NSString *status, NSString *detail)
{
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/wq-smoke-status.json"];
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"status": status, @"detail": detail} options:0 error:nil];
    [data writeToFile:path atomically:YES];
}
static void WQSmokeCheck(BOOL condition, NSString *detail)
{
    if (!condition) { WQSmokeStatus(@"FAIL", detail); abort(); }
}
static void WQSmokeFence(void (^next)(void))
{
    dispatch_async(wq_io(), ^{ dispatch_async(dispatch_get_main_queue(), next); });
}
static void WQRunBrowserSmoke(UIWindow *window, NSString *phase)
{
    WQNavigationController *nav = (id)window.rootViewController;
    if ([phase isEqual:@"restore"]) {
        [nav wq_restoreTabsWithFallback:nil];
        WQSmokeFence(^{
            WQSmokeCheck([nav.topViewController isKindOfClass:WQDirViewController.class], @"restored directory screen");
            WQSmokeCheck([((WQDirViewController *)nav.topViewController).wq_path.lastPathComponent isEqual:@"B"], @"restored selected tab");
            UIButton *first = [UIButton new]; first.tag = 0; [nav browserTabPressed:first];
            WQSmokeCheck([((WQDirViewController *)nav.topViewController).wq_path.lastPathComponent isEqual:@"A"], @"restored first tab");
            [nav newBrowserTab];
            UIButton *third = [UIButton new]; third.tag = 2; [nav closeBrowserTab:third];
            WQSmokeCheck([nav.topViewController isKindOfClass:WQDirViewController.class], @"close tab preserves another folder");
            WQSmokeStatus(@"PASS", @"Relaunch restored tabs, selected folder and independent history; create/close passed.");
        });
        return;
    }
    NSString *base = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/WQBrowserSmoke"];
    NSString *a = [base stringByAppendingPathComponent:@"A"], *b = [base stringByAppendingPathComponent:@"B"];
    dispatch_async(wq_io(), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm createDirectoryAtPath:[a stringByAppendingPathComponent:@"Sub"] withIntermediateDirectories:YES attributes:nil error:nil];
        [fm createDirectoryAtPath:b withIntermediateDirectories:YES attributes:nil error:nil];
        for (NSUInteger i = 0; i < 120; i++)
            [[@"fixture" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:[a stringByAppendingPathComponent:[NSString stringWithFormat:@"file-%03lu", (unsigned long)i]] atomically:YES];
        dispatch_async(dispatch_get_main_queue(), ^{
            WQDirViewController *first = [[WQDirViewController alloc] initWithPath:a title:@"A"];
            [nav pushViewController:first animated:NO];
            [nav wq_openNewTabAtPath:b title:@"B" readOnly:NO];
            WQSmokeCheck([((WQDirViewController *)nav.topViewController).wq_path isEqual:b], @"new tab selected");
            [nav pushViewController:[[WQDirViewController alloc] initWithPath:a title:@"A"] animated:NO];
            UIButton *select = [UIButton new]; select.tag = 0; [nav browserTabPressed:select];
            WQSmokeCheck(nav.topViewController == first && nav.viewControllers.count == 2, @"tabs keep independent navigation stacks");
            WQSmokeFence(^{
                [first.tableView layoutIfNeeded]; first.tableView.contentOffset = CGPointMake(0, 180);
                select.tag = 1; [nav browserTabPressed:select];
                [nav popViewControllerAnimated:NO]; // Return the second tab to B.
                select.tag = 0; [nav browserTabPressed:select];
                WQSmokeCheck(fabs(first.tableView.contentOffset.y - 180) < 2, @"tab switch preserves scroll position");
                NSString *source = [a stringByAppendingPathComponent:@"file-000"];
                wq_set_move_paths(@[source], @[wq_item_identity(source)], YES);
                select.tag = 1; [nav browserTabPressed:select];
                WQDirViewController *second = (id)nav.topViewController;
                WQSmokeCheck([second canMoveHere] && gWQCopyPending, @"clipboard is shared across tabs");
                [second copyHere];
                WQSmokeFence(^{
                    WQSmokeCheck([fm fileExistsAtPath:[b stringByAppendingPathComponent:@"file-000"]], @"copy between tabs");
                    [second dismissViewControllerAnimated:NO completion:^{
                        NSString *moveSource = [a stringByAppendingPathComponent:@"file-001"];
                        wq_set_move_paths(@[moveSource], @[wq_item_identity(moveSource)], NO);
                        [second moveHere];
                        WQSmokeFence(^{
                            WQSmokeCheck(![fm fileExistsAtPath:moveSource] && [fm fileExistsAtPath:[b stringByAppendingPathComponent:@"file-001"]], @"move between tabs");
                            [second dismissViewControllerAnimated:NO completion:^{
                                [nav saveBrowserTabs];
                                WQSmokeFence(^{ WQSmokeStatus(@"PASS", @"Tab switch, history, scroll, shared clipboard, copy and move passed."); });
                            }];
                        });
                    }];
                });
            });
        });
    });
}
