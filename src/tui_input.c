/* SPDX-License-Identifier: Apache-2.0 */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#endif
#include "tui_input.h"
#ifdef _WIN32
int agent_tui_input(void) {return 2;}
#else
#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <stddef.h>
#include <stdio.h>
#include <sys/stat.h>
#include <termios.h>
#include <unistd.h>

static volatile sig_atomic_t interrupted;
static void input_signal(int signum) {interrupted=signum;}
static int pipe_write(const char *data,size_t length)
{
    while(length) {
        if(interrupted) return -1;
        ssize_t n=write(STDOUT_FILENO,data,length);
        if(n<0 && errno==EINTR) continue;
        if(n<=0) return -1;
        data+=n;length-=(size_t)n;
    }
    return 0;
}
static int put_mode(const struct termios *mode)
{
    int rc;
    do {rc=tcsetattr(STDIN_FILENO,TCSANOW,mode);} while(rc<0 && errno==EINTR);
    return rc;
}
int agent_tui_input(void)
{
    /* The helper is deliberately not a generic terminal mode switch:
     * it requires a foreground terminal and a parent monitoring pipe. */
    struct stat output;
    if(!isatty(STDIN_FILENO) || fstat(STDOUT_FILENO,&output) || !S_ISFIFO(output.st_mode) ||
        tcgetpgrp(STDIN_FILENO)!=getpgrp()) return 2;
    struct termios original,keys;
    if(tcgetattr(STDIN_FILENO,&original)) return 2;
    struct sigaction action={0};
    action.sa_handler=input_signal;
    sigemptyset(&action.sa_mask);
    const int signals[]={SIGINT,SIGTERM,SIGHUP,SIGQUIT,SIGTSTP,SIGTTIN};
    for(size_t i=0;i<sizeof(signals)/sizeof(signals[0]);++i)
        if(sigaction(signals[i],&action,NULL)) return 2;
    action.sa_handler=SIG_IGN;
    if(sigaction(SIGPIPE,&action,NULL) || sigaction(SIGTTOU,&action,NULL)) return 2;
    keys=original;
    /* Retain output settings and ISIG (interrupt/quit/suspend). Only
     * the input editor's canonical buffering and local echo are replaced. */
    keys.c_lflag &= (tcflag_t)~(ICANON|ECHO|ECHONL|IEXTEN);
    keys.c_cc[VMIN]=1;keys.c_cc[VTIME]=0;
    if(interrupted || put_mode(&keys)) return 2;
    int status=0;
    static const char hello[]="AGENT_TUI_INPUT 1\n";
    if(pipe_write(hello,sizeof(hello)-1)) goto done;
    for(;;) {
        struct pollfd fds[2]={{STDIN_FILENO,POLLIN,0},{STDOUT_FILENO,0,0}};
        if(interrupted) break;
        int rc=poll(fds,2,-1);
        if(rc<0) {
            if(errno==EINTR) continue;
            status=1;break;
        }
        /* Closing the parent's pipe must wake us even while no keys
         * are pressed. This also covers a terminated parent. */
        if(fds[1].revents&(POLLERR|POLLHUP|POLLNVAL)) break;
        if(fds[0].revents&POLLIN) {
            unsigned char bytes[2048];
            ssize_t n=read(STDIN_FILENO,bytes,sizeof(bytes));
            if(n<0 && errno==EINTR) continue;
            if(n<0) {status=1;break;}
            if(n==0) break;
            static const char hex[]="0123456789abcdef";
            char record[2+2*sizeof(bytes)+1];
            record[0]='D';record[1]=' ';
            for(size_t i=0;i<(size_t)n;++i) {
                record[2+2*i]=hex[bytes[i]>>4];
                record[3+2*i]=hex[bytes[i]&15u];
            }
            size_t length=2+2*(size_t)n;
            record[length++]='\n';
            if(pipe_write(record,length)) break;
        } else if(fds[0].revents&(POLLERR|POLLHUP|POLLNVAL)) break;
    }
done:
    /* Always restore the exact original terminal settings before exit,
     * including interrupted reads/writes and a parent disappearing. */
    if(put_mode(&original)) {fputs("Unable to restore terminal input mode\n",stderr);return 1;}
    if(interrupted) return 128+(int)interrupted;
    return status;
}
#endif
