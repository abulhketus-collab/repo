#import <UIKit/UIKit.h>

typedef void (^CocxacePresetHandler)(NSInteger presetValue, NSString *domain);

@interface CocxaceSettingsController : UITableViewController

@property (nonatomic, copy) void (^onDismiss)(void);

- (instancetype)initWithTitle:(NSString *)title
                       domain:(NSString *)domain
                   bundlePath:(NSString *)bundlePath
           reloadNotification:(NSString *)reloadNotification
                        modal:(BOOL)isModal
                resetDefaults:(NSDictionary<NSString *, id> *)resetDefaults
                presetHandler:(CocxacePresetHandler)presetHandler;

@end
