#include <sqlite3.h>
#include <stdint.h>
typedef void* YDoc;
YDoc yopenfile(const char *path);
void ydispose(YDoc);
int ykey(YDoc,int,const char *);
int ysize(YDoc,int);
int yitem(YDoc,int,int);
const char *yscalar(YDoc,int);
int fsfetch(const char *,const char *, unsigned char **,char *,int);
void fsreset(void);
int fspulse(void);
int fslock(const char *);
void fssignals(void);
int fsquit(void);
