#import "AFStore.h"
#import "AFHistory.h"

NSArray *TFVisibleResume(NSArray *cards, NSDictionary *removed);
NSArray *TFHomeOrder(NSArray *saved);
NSArray *TFHomeRows(AFStore *store, AFHistory *history, NSArray *order, NSArray *hidden);
