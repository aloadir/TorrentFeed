#import <Foundation/Foundation.h>
#define TFBackupLimit (8*1024*1024)
NSData *TFEncodeBackup(NSDictionary *snapshot);
NSDictionary *TFDecodeBackup(NSData *data);
NSDictionary *TFMergeBackup(NSDictionary *local, NSDictionary *incoming);
BOOL TFBackupPreference(NSString *key);
NSString *TFBackupReport(void);
#ifndef GNUSTEP
#import <UIKit/UIKit.h>
UIViewController *TFBackupScreen(void);
void TFOpenBackup(NSURL *url);
void TFRecoverBackup(void);
#endif
