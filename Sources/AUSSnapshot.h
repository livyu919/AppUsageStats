#pragma once
#import "AUSShared.h"
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <errno.h>
// Descend from the system-supplied container, never following app-controlled links.
static inline BOOL AUSWriteSnapshot(NSURL *container, NSDictionary *stats) {
    if (!container.isFileURL || !container.path.isAbsolutePath) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:stats format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    if (!data) return NO;
    int flags=O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC;
    int dir=open(container.fileSystemRepresentation,flags);
    if (dir<0) return NO;
    for (NSString *component in @[@"Library", @"Application Support"]) {
        const char *name=component.UTF8String;
        if (mkdirat(dir,name,0700)<0 && errno!=EEXIST) { close(dir); return NO; }
        int child=openat(dir,name,flags); close(dir); if(child<0) return NO; dir=child;
    }
    NSString *tmp=NSUUID.UUID.UUIDString;
    int fd=openat(dir,tmp.UTF8String,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
    if(fd<0){ close(dir); return NO; }
    size_t offset=0;
    while(offset<data.length){ ssize_t n=write(fd,(const char *)data.bytes+offset,data.length-offset); if(n<0 && errno==EINTR) continue; if(n<=0) break; offset+=n; }
    BOOL ok=close(fd)==0 && offset==data.length && renameat(dir,tmp.UTF8String,dir,AUSSnapshotName.UTF8String)==0;
    if(!ok) unlinkat(dir,tmp.UTF8String,0);
    close(dir); return ok;
}
