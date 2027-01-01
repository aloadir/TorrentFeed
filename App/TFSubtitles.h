#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
NSString *TFSubtitleProfile(NSString *title, NSString *file, NSString *hash);
NSArray *TFSubtitleLanguages(void);
NSInteger TFSubtitleChoice(NSArray *tracks, NSDictionary *prefs);
NSArray *TFParseCaptions(NSData *data);
NSString *TFCaption(NSArray *cues, double time);
NSString *TFSubtitleFolder(void);
NSArray *TFReadCaptions(NSString *path);
NSString *TFSubtitleReport(void);
#ifdef __cplusplus
}
#endif
