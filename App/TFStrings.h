#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
NSString *L(NSString *key);
NSArray *TFInterfaceCodes(void);
NSArray *TFInterfaceNames(void);
NSInteger TFInterfaceIndex(void);
void TFSetLanguage(NSInteger index);
NSLocale *TFLocale(void);
NSString *TFNumber(double value, NSInteger places);
NSString *TFSize(NSString *value);
NSString *TFTranslationReport(void);
#ifdef __cplusplus
}
#endif
