#import <Foundation/Foundation.h>

extern int extract(NSString* fileToExtract, NSString* extractionPath, NSProgress* progress);

/// Archives the contents of each source URL into a single archive (zip) at `outputPath`,
/// writing each source's files under the matching `prefixes` entry (e.g. "Documents", "LiveContainer").
/// Returns 0 on success.
extern int LCArchiveDirectories(NSArray<NSURL*>* _Nonnull sourceURLs,
                                NSArray<NSString*>* _Nonnull prefixes,
                                NSString* _Nonnull outputPath,
                                NSProgress* _Nullable progress);
