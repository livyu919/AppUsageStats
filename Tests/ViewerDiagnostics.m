#define main viewer_main
#define APELIN_BUILD_ID "offline-diagnostic"
#import "../Sources/Viewer/main.m"
#undef main
#include <assert.h>
int main(void) { @autoreleasepool {
    NSFileManager *fm=NSFileManager.defaultManager;
    NSURL *root=[NSURL fileURLWithPath:[fm.currentDirectoryPath stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
    NSURL *dir=[root URLByAppendingPathComponent:@"Library/Application Support"];
    assert([fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:NULL]);
    NSURL *file=[dir URLByAppendingPathComponent:AUSSnapshotName]; NSString *err=nil;
    assert(!ReadSnapshot(file, ^{return root;}, &err) && [err containsString:@"未找到统计副本"] && [err containsString:@"offline-diagnostic"] && [err containsString:file.path] && [err hasSuffix:@"：匹配"]);
    assert(!ReadSnapshot(file, ^{return dir;}, &err) && [err hasSuffix:@"：不匹配"]);
    assert(!ReadSnapshot(file, ^NSURL *{return nil;}, &err) && [err hasSuffix:@"无法核对"]);
    err=nil; assert([@{} writeToURL:file atomically:YES]); NSDictionary *empty=ReadSnapshot(file, ^{return root;}, &err); assert(empty && !empty.count && !err);
    NSDictionary *sample=@{@"test":@{@"total":@1,@"today":@1,@"week":@1,@"month":@1}}; assert([sample writeToURL:file atomically:YES]); assert([ReadSnapshot(file, ^{return root;}, &err) isEqual:sample]);
    NSURL *other=[root URLByAppendingPathComponent:@"other"];
    assert([ReadSnapshot(SnapshotURL(root,other), ^{return root;}, &err) isEqual:sample]);
    assert([ReadSnapshot(SnapshotURL(nil,dir), ^NSURL *{return nil;}, &err) isEqual:sample]);
    assert([fm removeItemAtURL:root error:NULL]); puts("PASS viewer diagnostic checks");
} }
