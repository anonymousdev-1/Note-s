#import <Foundation/Foundation.h>

extern int extract(NSString* fileToExtract, NSString* extractionPath, NSProgress* progress);

/// Archives the contents of each source URL into a single archive (zip) at `outputPath`,
/// writing each source's files under the matching `prefixes` entry (e.g. "Documents", "LiveContainer").
/// Returns 0 on success.
extern int LCArchiveDirectories(NSArray<NSURL*>* _Nonnull sourceURLs,
                                NSArray<NSString*>* _Nonnull prefixes,
                                NSString* _Nonnull outputPath,
                                NSProgress* _Nullable progress);

/// Same as LCArchiveDirectories, but resumable: progress (safe byte offset +
/// completed entry names) is persisted to `statePath`. If the process is killed
/// mid-run, calling again with the same outputPath/statePath continues where it
/// stopped instead of restarting. `resumed` (optional) reports whether this call
/// actually resumed previous progress. Returns 0 on success.
extern int LCArchiveDirectoriesResumable(NSArray<NSURL*>* _Nonnull sourceURLs,
                                         NSArray<NSString*>* _Nonnull prefixes,
                                         NSString* _Nonnull outputPath,
                                         NSString* _Nonnull statePath,
                                         NSProgress* _Nullable progress,
                                         BOOL* _Nullable resumed);

/// Same as extract(), but resumable: completed entry names are persisted to
/// `statePath` and skipped on a subsequent call. Returns 0 on success.
extern int extractResumable(NSString* _Nonnull fileToExtract,
                            NSString* _Nonnull extractionPath,
                            NSProgress* _Nullable progress,
                            NSString* _Nonnull statePath,
                            BOOL* _Nullable resumed);
