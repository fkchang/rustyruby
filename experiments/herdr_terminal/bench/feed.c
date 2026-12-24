// A real raw PTY, never a model. Each measured workload starts with one byte.
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <time.h>
#include <termios.h>
#include <string.h>

static void emit(const char *data, size_t len) {
    while (len) {
        ssize_t n=write(STDOUT_FILENO,data,len);
        if(n<=0)exit(1);
        data+=n; len-=n;
    }
}
static void frame(char key,int n){
    char buf[8192];
    int used=sprintf(buf,"\033[H%c%05d",key,n);
    if(key=='F'){
        for(int r=2;r<=32;r++)
            used+=sprintf(buf+used,"\033[%d;1H\033[3%dm%05d %-72s\033[m",r,1+(n+r)%7,n,"the quick brown fox jumps over the lazy dog | 0123456789 | red leader");
    }
    emit(buf,used);
}
int main(void){
    struct termios tty;
    if(tcgetattr(0,&tty))return 1;
    cfmakeraw(&tty);
    if(tcsetattr(0,TCSANOW,&tty))return 1;
    const char *ready="\033[?25l\033[HREADY!";
    emit(ready,strlen(ready));
    int keys=0;
    char key;
    while(read(0,&key,1)==1){
        if(key=='K')frame('K',++keys);
        if(key=='V')frame('V',1);
        if(key=='S'||key=='F'){
            int rate=key=='F'?60:12;
            uint64_t start=clock_gettime_nsec_np(CLOCK_MONOTONIC);
            for(int i=1;i<=rate*2;i++){
                long left=(long)(start+(uint64_t)i*1000000000/rate-clock_gettime_nsec_np(CLOCK_MONOTONIC));
                if(left>0)usleep(left/1000);
                frame(key,i);
            }
        }
        if(key=='B'||key=='H'){
            // 80 bytes per line including CRLF. 4,096,000 or 400,000 bytes.
            char buf[8000];
            for(int i=0;i<(key=='B'?512:50);i++){
                for(int j=0;j<100;j++){
                    char line[100];
                    sprintf(line,"L%05d %-71s\r\n",100*i+j,"herdr | lorem ipsum | 0123456789 | 0123456789");
                    memcpy(buf+j*80,line,80);
                }
                emit(buf,sizeof(buf));
            }
            frame(key,1);
        }
    }
}
