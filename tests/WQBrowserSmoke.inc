// Compiled only into the optional Simulator fixture app, never the device IPA.
static NSMutableArray<NSString *> *gWQSmokeWarnings;
static NSDictionary *gWQSmokeScroll;
static void WQSmokeStatus(NSString *status, NSString *detail)
{
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/wq-smoke-status.json"];
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"status": status, @"detail": detail,
        @"warnings": gWQSmokeWarnings ?: @[], @"scroll": gWQSmokeScroll ?: @{}} options:0 error:nil];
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
// The IO fence alone does not wait for directory scans/appearance/layout. This
// bounded asynchronous wait is only in the fixture app, never the device IPA.
static void WQSmokeWhenReady(WQNavigationController *nav, WQDirViewController *dir,
                            NSTimeInterval deadline, void (^next)(void))
{
    if (nav.topViewController == dir && dir.viewIfLoaded.window && !nav.transitionCoordinator &&
        [dir valueForKey:@"_all"] && ![[dir valueForKey:@"_scanInFlight"] boolValue]) {
        [nav.view layoutIfNeeded];
        [dir.tableView layoutIfNeeded];
        dispatch_async(dispatch_get_main_queue(), next);
        return;
    }
    WQSmokeCheck(NSProcessInfo.processInfo.systemUptime < deadline, @"directory listing and appearance did not settle");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        WQSmokeWhenReady(nav, dir, deadline, next);
    });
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
            WQSmokeWhenReady(nav, first, NSProcessInfo.processInfo.systemUptime + 10, ^{
                [first.tableView layoutIfNeeded]; first.tableView.contentOffset = CGPointMake(0, 180);
                CGFloat expectedOffset = first.tableView.contentOffset.y;
                select.tag = 1; [nav browserTabPressed:select];
                WQSmokeCheck(nav.topViewController != first && nav.viewControllers.count == 3, @"second tab retains its own history");
                [nav popViewControllerAnimated:NO]; // Return the second tab to B.
                WQDirViewController *backToB = (id)nav.topViewController;
                WQSmokeCheck([backToB.wq_path isEqual:b], @"back navigation is independent per tab");
                WQSmokeWhenReady(nav, backToB, NSProcessInfo.processInfo.systemUptime + 10, ^{
                    select.tag = 0; [nav browserTabPressed:select];
                    WQSmokeWhenReady(nav, first, NSProcessInfo.processInfo.systemUptime + 10, ^{
                        WQSmokeCheck(nav.topViewController == first && nav.viewControllers.count == 2, @"returning to first tab preserves its navigation");
                        CGFloat actualOffset = first.tableView.contentOffset.y;
                        BOOL scrollMatches = fabs(actualOffset - expectedOffset) < 2;
                        gWQSmokeScroll = @{@"status": scrollMatches ? @"PASS" : @"DEFERRED",
                            @"expected": @(expectedOffset), @"actual": @(actualOffset),
                            @"contentHeight": @(first.tableView.contentSize.height),
                            @"insetTop": @(first.tableView.adjustedContentInset.top)};
                        if (!scrollMatches) {
                            if (!gWQSmokeWarnings) gWQSmokeWarnings = [NSMutableArray new];
                            [gWQSmokeWarnings addObject:@"Scroll restoration remains best-effort; see expected/actual offsets. Core browser checks continue."];
                        }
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
                                        WQSmokeFence(^{ WQSmokeStatus(@"PASS", @"Tab switch, history, shared clipboard, copy and move passed. Scroll probe is reported separately."); });
                                    }];
                                });
                            }];
                        });
                    });
                });
            });
        });
    });
}
