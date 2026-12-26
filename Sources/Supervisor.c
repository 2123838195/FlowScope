// Supervise just our worker, never signal the proxy. Monotonic uptime excludes sleep.
#include <signal.h>
#include <unistd.h>
#include <stdlib.h>
#include <stdio.h>
#include <errno.h>
#include <sys/wait.h>
#include <poll.h>
#include <time.h>
#include <sys/stat.h>
static volatile sig_atomic_t quitting;
static void stop(int n){quitting=1;}
static double uptime(void){return clock_gettime_nsec_np(CLOCK_UPTIME_RAW)/1e9;}
int main(int argc,char **argv){
  if(argc<2)return 64;
  umask(077);
  signal(SIGTERM,stop);signal(SIGINT,stop);
  int fds[2];if(pipe(fds))return 71;
  pid_t child=fork();if(child<0)return 71;
  if(child==0){
    close(fds[0]);if(dup2(fds[1],STDOUT_FILENO)<0)_exit(71);close(fds[1]);
    execv(argv[1],argv+1);_exit(71);
  }
  close(fds[1]);struct pollfd pfd={fds[0],POLLIN,0};
  double last=uptime(),term=0;
  for(;;){
    int status=0;
    int state=waitpid(child,&status,WNOHANG);
    if(state==child)return quitting?0:(WIFEXITED(status)?WEXITSTATUS(status):71);
    if(state<0&&errno!=EINTR)return 71;
    int r=poll(&pfd,1,1000);
    if(r>0){
      char tmp[256];ssize_t n=read(fds[0],tmp,sizeof(tmp));
      if(n>0)last=uptime();else usleep(20000);
    }
    if(!term&&(quitting||uptime()-last>10)){kill(child,SIGTERM);term=uptime();}
    if(term&&uptime()-term>1.5){kill(child,SIGKILL);waitpid(child,NULL,0);return quitting?0:71;}
  }
}
