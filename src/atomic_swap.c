// macOS same-volume atomic exchange: the installed name is never missing.
#include <stdio.h>
#include <sys/stat.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
int main(int argc,char **argv){
    struct stat a,b;
    if(argc!=3||lstat(argv[1],&a)||lstat(argv[2],&b)||!S_ISDIR(a.st_mode)||!S_ISDIR(b.st_mode)||a.st_dev!=b.st_dev){
        fprintf(stderr,"atomic-swap: two existing directories on one volume required\n");return 2;
    }
    if(renameatx_np(AT_FDCWD,argv[1],AT_FDCWD,argv[2],RENAME_SWAP)!=0){perror("atomic-swap");return 1;}
    return 0;
}
