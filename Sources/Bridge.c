#include "Bridge.h"
#include "yaml.h"
#include <curl/curl.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <bsm/libbsm.h>
#include <fcntl.h>
#include <signal.h>
#include <errno.h>

// Walk only the whitelisted YAML fields. Never expand aliases recursively.
YDoc yopenfile(const char *path) {
  int fd=open(path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK);
  if(fd<0)return NULL;
  struct stat st;
  if(fstat(fd,&st)||!S_ISREG(st.st_mode)||st.st_size>16*1024*1024){close(fd);return NULL;}
  FILE *f=fdopen(fd,"r");
  if(!f){close(fd);return NULL;}
  yaml_parser_t parser;
  if(!yaml_parser_initialize(&parser)){fclose(f);return NULL;}
  yaml_document_t *doc=calloc(1,sizeof(*doc));
  yaml_parser_set_input_file(&parser,f);
  if(doc&&!yaml_parser_load(&parser,doc)){free(doc);doc=NULL;}
  yaml_parser_delete(&parser);fclose(f);
  if(doc&&!yaml_document_get_root_node(doc)){ydispose(doc);return NULL;}
  return doc;
}
void ydispose(YDoc d){yaml_document_delete(d);free(d);}
static yaml_node_t *ynode(YDoc doc,int i){return i>0?yaml_document_get_node(doc,i):NULL;}
const char *yscalar(YDoc doc,int i){
  yaml_node_t *x=ynode(doc,i);
  return x&&x->type==YAML_SCALAR_NODE?(const char*)x->data.scalar.value:NULL;
}
int ykey(YDoc d,int i,const char *k){
  yaml_node_t *x=ynode(d,i);
  if(!x||x->type!=YAML_MAPPING_NODE)return 0;
  for(yaml_node_pair_t *p=x->data.mapping.pairs.start;p<x->data.mapping.pairs.top;p++){
    const char *s=yscalar(d,p->key); if(s&&!strcmp(k,s))return p->value;
  }
  return 0;
}
int ysize(YDoc d,int i){
  yaml_node_t *x=ynode(d,i);
  if(!x||x->type!=YAML_SEQUENCE_NODE)return -1;
  return (int)(x->data.sequence.items.top-x->data.sequence.items.start);
}
int yitem(YDoc d,int i,int p){
  return p>=0&&p<ysize(d,i)?ynode(d,i)->data.sequence.items.start[p]:0;
}
static CURL *h;
static unsigned char *buf;
static size_t len,cap;
static size_t collect(char *p,size_t n,size_t m,void *ctx) {
  size_t t=n*m;
  if(t>16*1024*1024-len)return 0;
  if(t+len>cap){
    size_t c=2*(t+len);void *tmp=realloc(buf,c);if(!tmp)return 0;
    buf=tmp;cap=c;
  }
  memcpy(buf+len,p,t);len+=t;
  return t;
}
void fsreset(void){if(h)curl_easy_cleanup(h);h=NULL;free(buf);buf=NULL;cap=0;}
int fsfetch(const char *path,const char *endpoint,unsigned char **out,char *identity,int size){
  if(!h){
    h=curl_easy_init();if(!h)return -1;
    curl_easy_setopt(h,CURLOPT_UNIX_SOCKET_PATH,path);
    curl_easy_setopt(h,CURLOPT_PROXY,"");
    curl_easy_setopt(h,CURLOPT_NOSIGNAL,1L);
    curl_easy_setopt(h,CURLOPT_CONNECTTIMEOUT_MS,700L);
    curl_easy_setopt(h,CURLOPT_TIMEOUT_MS,1500L);
    curl_easy_setopt(h,CURLOPT_WRITEFUNCTION,collect);
  }
  curl_easy_setopt(h,CURLOPT_URL,endpoint);
  len=0;
  CURLcode code=curl_easy_perform(h);
  if(code!=CURLE_OK)return code==CURLE_COULDNT_CONNECT ? -1:-4;
  long status=0;curl_easy_getinfo(h,CURLINFO_RESPONSE_CODE,&status);
  if(status!=200)return -2;
  curl_socket_t s;
  if(curl_easy_getinfo(h,CURLINFO_ACTIVESOCKET,&s)!=CURLE_OK)return -3;
  audit_token_t a;socklen_t al=sizeof(a);
  if(getsockopt(s,SOL_LOCAL,LOCAL_PEERTOKEN,&a,&al)||al!=sizeof(a))return -3;
  static char boot[128];size_t n=sizeof(boot);
  if(!boot[0]&&sysctlbyname("kern.bootsessionuuid",boot,&n,NULL,0))return -3;
  snprintf(identity,size,"%s/%d/%d",boot,audit_token_to_pid(a),audit_token_to_pidversion(a));
  *out=buf;return (int)len;
}
int fslock(const char *path) {
  int f=open(path,O_RDWR|O_CREAT|O_NOFOLLOW,0600);
  if(f<0)return -1;
  if(flock(f,LOCK_EX|LOCK_NB)){close(f);return -2;}
  return f;
}
static volatile sig_atomic_t stop;
static void stopping(int signo){stop=1;}
void fssignals(void){signal(SIGPIPE,SIG_IGN);signal(SIGTERM,stopping);signal(SIGINT,stopping);}
int fsquit(void){return stop;}
int fspulse(void){return write(STDOUT_FILENO,".",1)==1;}
