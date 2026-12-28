#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

BOOL SileoSystemTranslationAvailable(void);
void SileoSystemTranslationPairs(void (^completion)(NSArray<NSArray<NSString *> *> * _Nullable pairs));
/// 提前把翻译引擎的会话和语言对拉起来，首个页面就不必再等模型加载。
void SileoWarmUpSystemTranslation(void);
typedef void (^SileoTranslationCancellation)(void);
SileoTranslationCancellation SileoSystemTranslate(NSString *text, NSString *source, NSString *target, BOOL offline,
                                                  void (^completion)(NSString * _Nullable translation));

NS_ASSUME_NONNULL_END
