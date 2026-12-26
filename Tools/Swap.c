// Swap two verified bundles on one volume without a gap in the launch path.
#include <stdio.h>
#include <sys/stat.h>
#include <string.h>
#include <errno.h>
int main(int argc, char **argv) {
    if (argc != 3) return 64;
    struct stat a,b;
    if (lstat(argv[1],&a) || lstat(argv[2],&b) ||
        !S_ISDIR(a.st_mode) || !S_ISDIR(b.st_mode) ||
        a.st_dev!=b.st_dev) return 65;
    if (renamex_np(argv[1],argv[2],RENAME_SWAP)<0) {
        fprintf(stderr,"swap: %s\n",strerror(errno));
        return 1;
    }
    return 0;
}
