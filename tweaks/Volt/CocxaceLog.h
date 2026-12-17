#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

void CocxaceLogEvent(NSString *tweak, NSString *level, NSString *event, NSString * _Nullable detail);

#define CocxaceLog(tweak, level, event, fmt, ...) \
    CocxaceLogEvent(tweak, level, event, [NSString stringWithFormat:fmt, ##__VA_ARGS__])

NS_ASSUME_NONNULL_END
