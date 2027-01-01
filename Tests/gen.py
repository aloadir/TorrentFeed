# Test-only: expand properties for the old Linux Objective-C runtime.
import re, sys
out=sys.argv[1]
open(f'{out}/TFSubtitles.h','w').write(open('../App/TFSubtitles.h').read())
h=open('../App/TFNyaaFeed.h').read(); m=open('../App/TFNyaaFeed.m').read()
ext=re.search(r'@interface AFFeedParser \(\)\n(.*?)@end\n',m,re.S)
m=m.replace(ext.group(0),'')
h=h.replace('@interface AFFeedParser : NSObject <NSXMLParserDelegate>\n','@interface AFFeedParser : NSObject <NSXMLParserDelegate>\n'+ext.group(1))
def done(h,m,classes,name):
    for c in classes:
        b=re.search(r'@interface %s : NSObject.*?\n(.*?)@end'%c,h,re.S)
        iv=[];sy=[]
        for t,names in re.findall(r'@property \([^)]*\) (\w+)\s*(.*?);',b.group(1)):
            for n in names.split(','):
                n=n.strip(); st='*' if n[0]=='*' else ''; n=n.strip('* ')
                iv.append(f'{t} {st}_{n};'); sy.append(f'@synthesize {n}=_{n};')
        h=re.sub(r'(@interface %s : NSObject[^\n]*)\n'%c, lambda x:x.group(1)+' {'+' '.join(iv)+'}\n',h,count=1)
        m=re.sub(r'@implementation %s\n'%c,lambda x:x.group(0)+' '.join(sy)+'\n',m,count=1)
    open(f'{out}/{name}.h','w').write(h); open(f'{out}/{name}.m','w').write(m)
done(h,m,['AFFeedParser'],'TFNyaaFeed')
done(open('../App/AFCore.h').read(),open('../App/AFCore.m').read()+'\n'+open('../App/TFSubtitles.m').read(),['AFPiece','AFItem','AFItemFilter','TFReleaseGroup'],'AFCore')
done(open('../App/TFProvider.h').read(),open('../App/TFSearchCoordinator.m').read(),['TFResponse'],'TFProvider')
done(open('../App/AFHistory.h').read(),open('../App/AFHistory.m').read(),['AFWatch'],'AFHistory')
open(f'{out}/test.m','w').write(open('test.m').read())
open(f'{out}/providers.h','w').write(open('providers.h').read())
for suffix in ('.h', '.m'):
    filename = 'TFSourcePreferences' + suffix
    open(f'{out}/{filename}', 'w').write(open('../App/' + filename).read())
for suffix in ('.h', '.m'):
    filename = 'TFJSON' + suffix
    open(f'{out}/{filename}', 'w').write(open('../App/' + filename).read())

open(f'{out}/TFPlayerLogic.h','w').write(open('../App/TFPlayerLogic.h').read())

for suffix in ('.h', '.m'):
    filename = 'TFBackup' + suffix
    open(f'{out}/{filename}', 'w').write(open('../App/' + filename).read())

# Exercise the same isolated Following and Home fixtures as device diagnostics.
# GNUstep's legacy runtime lacks dispatch queues and Objective-C subscripting.
# Run writes synchronously and leave UIKit/network refresh to device testing.
for suffix in ('.m', '.h'):
    path = 'TFHome' + suffix
    open(f'{out}/{path}', 'w').write(open('../App/' + path).read())
h = open('../App/AFStore.h').read()
s = open('../App/AFStore.m').read().replace('#import "AFClient.h"', '')
s = s[:s.index('- (void)refresh:')] + s[s.index('// Use a separate directory'):]
s = s[:s.index('+ (AFStore *)shared')] + s[s.index('- (instancetype)init { if ((self = [self initWithDirectory:'):]
ivars = re.search(r'@implementation AFStore (\{.*?\})', s)
h = h.replace('@interface AFStore : NSObject', '@interface AFStore : NSObject ' + ivars[1].replace('dispatch_queue_t', 'int'))
s = s.replace(ivars[0], '@implementation AFStore')
s = s.replace('dispatch_queue_create("torrentfeed.io", DISPATCH_QUEUE_SERIAL)', '0')
s = re.sub(r'dispatch_async\(_io, \^\{(.*?)\}\);', r'{\1}', s, flags=re.S)
s = s.replace('dispatch_sync(store->_io, ^{});', '')
s = s.replace('d[k] = v', '[d setObject:v forKey:k]').replace('d[k]', '[d objectForKey:k]')
s = s.replace('_cache[s.ident] = c = TFMergeItems(a);', 'c = TFMergeItems(a); [_cache setObject:c forKey:s.ident];')
s = s.replace('_cache[s.ident] = items;', '[_cache setObject:items forKey:s.ident];')
s = s.replace('_cache[s.ident]', '[_cache objectForKey:s.ident]').replace('_series[a]', '[_series objectAtIndex:a]')
s = s.replace('_sourceIDs = @', 'self.sourceIDs = @').replace('_ident =', 'self.ident =').replace('_seen = @', 'self.seen = @')
done(h, s, ['AFSeries'], 'AFStore')
