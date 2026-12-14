// macOS same-volume atomic exchange: the installed name is never missing.
#include <stdio.h>
#include <sys/stat.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/file.h>
#include <unistd.h>
#include <stdlib.h>
#include <time.h>
// The lock file is never unlinked: flock releases it on process death.
// Hold it only while the exact parent shell remains alive.
static int hold_lock(const char *path,const char *ready,const char *parent){
    char *end=NULL;long pid=strtol(parent,&end,10);
    if(!end||*end||pid<=1||pid!=getppid())return 2;
    int fd=open(path,O_CREAT|O_RDWR|O_NOFOLLOW|O_CLOEXEC,0600);
    struct stat st;
    if(fd<0||fstat(fd,&st)||!S_ISREG(st.st_mode)||st.st_uid!=getuid()||flock(fd,LOCK_EX|LOCK_NB)){if(fd>=0)close(fd);return 1;}
    int marker=open(ready,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0600);
    if(marker<0){close(fd);return 1;}close(marker);
    struct timespec delay={0,100000000};
    while(getppid()==pid)nanosleep(&delay,NULL);
    close(fd);return 0;
}
int main(int argc,char **argv){
    if(argc==2&&strcmp(argv[1],"--supports-lock")==0)return 0;
    if(argc==5&&strcmp(argv[1],"--hold-lock")==0)return hold_lock(argv[2],argv[3],argv[4]);
    struct stat a,b;
    if(argc!=3||lstat(argv[1],&a)||lstat(argv[2],&b)||!S_ISDIR(a.st_mode)||!S_ISDIR(b.st_mode)||a.st_dev!=b.st_dev){
        fprintf(stderr,"atomic-swap: two existing directories on one volume required\n");return 2;
    }
    if(renameatx_np(AT_FDCWD,argv[1],AT_FDCWD,argv[2],RENAME_SWAP)!=0){perror("atomic-swap");return 1;}
    return 0;
}
