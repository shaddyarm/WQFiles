//
//  WQDir.h
//  WQ Files folder browser interface
//  Modified 2026-11-26: retained browser tab state.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface WQDirViewController : UITableViewController <UIDocumentPickerDelegate, UISearchResultsUpdating>
@property (nonatomic) BOOL readOnly;
@property (nonatomic, readonly) NSString *wq_path;
@property (nonatomic, readonly) NSString *wq_folderTitle;
- (void)wq_restoreScrollOffset:(NSNumber *)offset;
- (NSNumber *)wq_scrollOffset;
- (instancetype)initWithPath:(NSString *)path title:(NSString *_Nullable)title;
@end

// Implemented by the existing navigation controller; directory screens and
// context menus share it without replacing the application's navigation model.
@protocol WQBrowserTabs <NSObject>
- (void)wq_openNewTabAtPath:(NSString *)path title:(NSString *_Nullable)title readOnly:(BOOL)readOnly;
- (void)wq_restoreTabsWithFallback:(NSDictionary *_Nullable)last;
@end

NS_ASSUME_NONNULL_END
