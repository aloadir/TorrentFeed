#import "TFStrings.h"
#import <UIKit/UIKit.h>
#import "AFStore.h"
#import "AFClient.h"
#ifdef __cplusplus
extern "C" {
#endif

// The tabs, in the order they appear.
enum { AFTabHome, AFTabSeries, AFTabSearch, AFTabStream, AFTabHistory, AFTabSettings };
UITabBarController *AFTabs(void);
NSString *TFLocalizedCount(NSInteger total, NSInteger shown, BOOL full);
void AFSelectTab(NSInteger tab);

typedef NS_ENUM(NSInteger, AFTheme) { AFThemeLight, AFThemeGray, AFThemeBlack };
extern NSString *const AFThemeChanged;
AFTheme AFCurrentTheme(void);
void AFSetTheme(AFTheme t);                          // saves it and rebuilds the screens
UIColor *AFTint(void), *AFInk(void), *AFSoft(void), *AFGreen(void), *AFRed(void), *AFOrange(void);
UIColor *TFAccent(NSInteger theme, NSInteger rgb, BOOL fill), *TFPlayerTint(BOOL fill);
NSInteger TFCurrentRGB(void);
UIViewController *TFAppearance(void);
UIColor *AFFill(void);                               // behind white text: buttons, badges, chosen pieces
UIColor *AFBack(void), *AFGroupBack(void), *AFCard(void), *AFLine(void), *AFBar(void), *AFHead(void), *AFNewRow(void), *AFField(void);
void AFStyleBars(void), AFStyleTable(UITableView *t), AFStyleCell(UITableViewCell *c), AFStyleSearchBar(UISearchBar *b);
void AFPresent(UIViewController *vc, UIAlertController *a);
UIKeyboardAppearance AFKeyboard(void);
UIBarStyle AFBarStyle(void);
NSString *AFDateText(NSDate *d);
NSString *TFSearchCategory(void);
NSString *AFCategoryName(NSString *code), *AFFilterName(NSString *code);
NSArray *AFCategoryCodes(void), *AFFilterCodes(void);
void AFToast(NSString *text);
void AFToastAction(NSString *text, NSString *button, void (^tap)(void));   // stays longer, with a button
void AFCopyMagnet(AFItem *item);
void AFPlay(AFItem *item);                           // on the Stream tab; warns about formats the iPad 2 can't play
// Action sheet anchored to a view (iPad needs an anchor).
void AFSheet(UIViewController *vc, UIView *anchor, NSString *title, NSArray *names, void (^pick)(NSInteger i));
void AFAlert(UIViewController *vc, NSString *title, NSString *text);

@interface AFItemCell : UITableViewCell
@property (nonatomic, copy) void (^onPlay)(void), (^onCopy)(void);     // the button; holding the row
- (void)show:(AFItem *)item isNew:(BOOL)isNew;
- (void)showVersion:(AFItem *)item preferred:(BOOL)preferred;
+ (CGFloat)heightFor:(AFItem *)item width:(CGFloat)w;
@end

@interface AFPiecesView : UIView
@property (nonatomic, strong) NSArray *pieces;
@property (nonatomic, copy) void (^onTap)(AFPiece *p);
- (void)reload;
- (CGFloat)heightForWidth:(CGFloat)w;
@end

// Table screen in the current colors.
@interface AFTableController : UITableViewController
@end
@interface TFHomeController : AFTableController
@end
@interface AFSeriesController : AFTableController
@end
@interface TFSourcesController : AFTableController
- (instancetype)initWithSelection:(NSArray *)ids apply:(void (^)(NSArray *))apply;
- (instancetype)initWithApplied:(void (^)(void))applied;
@end
@interface AFSearchController : AFTableController
@end
@interface AFResultsController : AFTableController
- (instancetype)initWithSeries:(AFSeries *)s;
@end
@interface AFBuilderController : AFTableController
- (instancetype)initWithTitle:(NSString *)title query:(NSString *)query category:(NSString *)c filter:(NSString *)f sourceIDs:(NSArray *)ids;
- (instancetype)initWithSeries:(AFSeries *)s;
@end
@interface AFStreamController : UIViewController
@end
@interface AFHistoryController : AFTableController
@end
@interface AFLogController : UIViewController
@end
// Order, 0 seeders and time. One for the Search tab, one for all series pages.
@interface AFItemFilterController : AFTableController
+ (AFItemFilter *)filterNamed:(NSString *)name;      // "search" or "series"
- (instancetype)initWithName:(NSString *)name changed:(void (^)(void))changed;
@end
void AFShowPanel(UIViewController *vc, UIViewController *panel, UIBarButtonItem *from);
NSString *AFFilterTitle(NSInteger count);
UIView *AFCountHeader(NSString *text, CGFloat width);
@interface TFDiagnosticsController : UIViewController @end
@interface AFSettingsController : AFTableController
@end
#ifdef __cplusplus
}
#endif
