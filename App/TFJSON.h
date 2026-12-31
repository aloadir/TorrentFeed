#import "AFCore.h"

// Foundation-only adapters. A nil result indicates invalid data, not zero hits.
NSString *TFSearchURL(NSString *source, NSString *query, NSString *imdb);
NSString *TFShowID(NSData *data, NSString *query); // empty means no matching show
NSArray *TFReadReleases(NSString *source, NSData *data, NSString *query);
