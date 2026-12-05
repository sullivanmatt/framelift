/* SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL */
#include <stdlib.h>
#include <stdbool.h>
#include <stdio.h>
#include <fcntl.h>
#include <errno.h>
#include <pthread.h>
#include <unistd.h>
static bool fail_allocation;
static void *test_malloc(size_t size) { if(fail_allocation)return NULL;return malloc(size); }
#define malloc test_malloc
#include "../third_party/chiaki-ng/lib/src/remote/holepunch.c"
#undef malloc
#include <chiaki/remote/rudp.h>

#define CHECK(test) do { if(!(test)){fprintf(stderr,"PSN failure at line %d: %s\n",__LINE__,#test);exit(1);} } while(0)
static ChiakiLog log_state;
static Session *session(void) {
    Session *s=chiaki_holepunch_session_init("offline-fixture",&log_state);CHECK(s);return s;
}
static void unlocked(Session *s) {
    CHECK(chiaki_mutex_trylock(&s->state_mutex)==CHIAKI_ERR_SUCCESS);
    chiaki_mutex_unlock(&s->state_mutex);
    CHECK(chiaki_mutex_trylock(&s->notif_mutex)==CHIAKI_ERR_SUCCESS);
    chiaki_mutex_unlock(&s->notif_mutex);
}
static void parse_case(bool start,NotificationType type,const char *json,ChiakiErrorCode expected,bool alloc_fail,bool cancel) {
    Session *s=session();s->state=SESSION_STATE_CREATED|SESSION_STATE_CLIENT_JOINED;
    Notification *n=newNotification(type,json_tokener_parse(json),NULL,0);CHECK(n&&n->json);
    enqueueNq(s->ws_notification_queue,n);
    if(cancel)chiaki_holepunch_main_thread_cancel(s,true);
    bool finished=true;fail_allocation=alloc_fail;
    ChiakiErrorCode err=start?process_start_notification(s,n,CHIAKI_HOLEPUNCH_CONSOLE_TYPE_PS5,&finished):process_create_notification(s,n,&finished);
    fail_allocation=false;CHECK(err==expected);unlocked(s);
    CHECK(clear_notification(s,n)==CHIAKI_ERR_SUCCESS);CHECK(!s->ws_notification_queue->front);
    s->session_id[0]=0;chiaki_holepunch_session_fini(s);
}
typedef struct {Session *s;ChiakiErrorCode result;} Wait;
static void *waiter(void *arg) {Wait *w=arg;Notification *n=NULL;w->result=wait_for_notification(w->s,&n,NOTIFICATION_TYPE_MEMBER_CREATED,10000);return NULL;}
static void *delay_worker(void *arg) {usleep(20000);*(bool*)arg=true;return NULL;}
typedef struct {Session *s;CURLcode result;unsigned port;} Http;
static void *http_waiter(void *arg) {
    Http *h=arg;CURL *curl=curl_easy_init();CHECK(curl);
    char url[80];snprintf(url,sizeof(url),"http://127.0.0.1:%u/",h->port);
    curl_easy_setopt(curl,CURLOPT_URL,url);curl_easy_setopt(curl,CURLOPT_PROXY,"");curl_easy_setopt(curl,CURLOPT_TIMEOUT,5L);
    curl_session_cancelable(curl,h->s);h->result=curl_easy_perform(curl);curl_easy_cleanup(curl);return NULL;
}
typedef struct {Session *s;int sock;unsigned port;bool result;} Stun;
static void *stun_waiter(void *arg) {
    Stun *s=arg;StunServer server={"127.0.0.1",s->port};char addr[INET6_ADDRSTRLEN];uint16_t port;
    s->result=stun_get_external_address_from_server(&log_state,&server,addr,&port,&s->sock,true,&s->s->select_pipe);return NULL;
}
static unsigned bound_port(int sock) {
    struct sockaddr_in addr={.sin_family=AF_INET,.sin_addr.s_addr=htonl(INADDR_LOOPBACK)};
    CHECK(bind(sock,(struct sockaddr*)&addr,sizeof(addr))==0);socklen_t len=sizeof(addr);
    CHECK(getsockname(sock,(struct sockaddr*)&addr,&len)==0);return ntohs(addr.sin_port);
}
int main(void) {
    chiaki_log_init(&log_state,0,NULL,NULL);
    parse_case(false,NOTIFICATION_TYPE_SESSION_CREATED,"{}",CHIAKI_ERR_UNKNOWN,false,false);
    parse_case(false,NOTIFICATION_TYPE_SESSION_CREATED,"{\"to\":{\"onlineId\":17}}",CHIAKI_ERR_UNKNOWN,false,false);
    parse_case(false,NOTIFICATION_TYPE_SESSION_CREATED,"{\"to\":{\"onlineId\":\"test\"}}",CHIAKI_ERR_MEMORY,true,false);
    parse_case(false,NOTIFICATION_TYPE_SESSION_CREATED,"{\"to\":{\"onlineId\":\"test\"}}",CHIAKI_ERR_SUCCESS,false,false);
    parse_case(false,NOTIFICATION_TYPE_MEMBER_CREATED,"{}",CHIAKI_ERR_CANCELED,false,true);
    parse_case(true,NOTIFICATION_TYPE_MEMBER_CREATED,"{}",CHIAKI_ERR_UNKNOWN,false,false);
    parse_case(true,NOTIFICATION_TYPE_CUSTOM_DATA1_UPDATED,"{}",CHIAKI_ERR_UNKNOWN,false,false);
    parse_case(true,NOTIFICATION_TYPE_CUSTOM_DATA1_UPDATED,"{\"body\":{\"data\":{\"customData1\":\"bad\"}}}",CHIAKI_ERR_UNKNOWN,false,false);
    parse_case(true,NOTIFICATION_TYPE_UNKNOWN,"{}",CHIAKI_ERR_UNKNOWN,false,false);
    for(int mode=0;mode<4;++mode) {
        Session *s=session();Wait w={s,CHIAKI_ERR_UNKNOWN};pthread_t t;
        if(mode==0)chiaki_holepunch_main_thread_cancel(s,true);
        if(mode==1)websocket_finished(s);
        const uint64_t begin=chiaki_time_now_monotonic_ms();
        CHECK(pthread_create(&t,NULL,waiter,&w)==0);
        if(mode>=2){usleep(20000);if(mode==2)chiaki_holepunch_main_thread_cancel(s,true);else websocket_finished(s);}
        CHECK(pthread_join(t,NULL)==0);CHECK(chiaki_time_now_monotonic_ms()-begin<500);
        CHECK(w.result==((mode==0||mode==2)?CHIAKI_ERR_CANCELED:CHIAKI_ERR_NETWORK));unlocked(s);chiaki_holepunch_session_fini(s);
    }
    Session *s=session();int control=socket(AF_INET,SOCK_DGRAM,0),data=socket(AF_INET,SOCK_DGRAM,0);CHECK(control>=0&&data>=0);
    s->ctrl_sock=control;s->data_sock=data;chiaki_holepunch_session_fini(s);
    CHECK(fcntl(control,F_GETFD)==-1&&errno==EBADF);CHECK(fcntl(data,F_GETFD)==-1&&errno==EBADF);
    s=session();int owned=socket(AF_INET,SOCK_DGRAM,0);s->ctrl_sock=owned;
    ChiakiRudp r=chiaki_rudp_init(&s->ctrl_sock,&log_state);CHECK(r);CHECK(CHIAKI_SOCKET_IS_INVALID(s->ctrl_sock));
    chiaki_holepunch_session_fini(s);CHECK(fcntl(owned,F_GETFD)>=0);chiaki_rudp_fini(r);CHECK(fcntl(owned,F_GETFD)==-1);
    s=session();bool joined=false;CHECK(chiaki_thread_create(&s->ws_thread,delay_worker,&joined)==CHIAKI_ERR_SUCCESS);s->ws_thread_created=true;
    chiaki_holepunch_main_thread_cancel(s,true);chiaki_holepunch_session_fini(s);CHECK(joined);
    s=session();int listener=socket(AF_INET,SOCK_STREAM,0);CHECK(listener>=0);
    int selected=socket(AF_INET,SOCK_DGRAM,0);CHECK(selected>=0);
    *chiaki_get_holepunch_sock(s,CHIAKI_HOLEPUNCH_PORT_TYPE_CTRL)=selected;
    Http http={s,CURLE_OK,bound_port(listener)};CHECK(listen(listener,1)==0);pthread_t worker;
    CHECK(pthread_create(&worker,NULL,http_waiter,&http)==0);usleep(20000);
    uint64_t begin=chiaki_time_now_monotonic_ms();chiaki_holepunch_main_thread_cancel(s,true);
    CHECK(pthread_join(worker,NULL)==0);CHECK(http.result==CURLE_ABORTED_BY_CALLBACK);
    CHECK(chiaki_time_now_monotonic_ms()-begin<2000);close(listener);chiaki_holepunch_session_fini(s);
    CHECK(fcntl(selected,F_GETFD)==-1&&errno==EBADF);
    s=session();listener=socket(AF_INET,SOCK_DGRAM,0);CHECK(listener>=0);
    Stun stun={s,socket(AF_INET,SOCK_DGRAM,0),bound_port(listener),true};CHECK(stun.sock>=0);
    CHECK(pthread_create(&worker,NULL,stun_waiter,&stun)==0);usleep(20000);
    begin=chiaki_time_now_monotonic_ms();chiaki_holepunch_main_thread_cancel(s,true);
    CHECK(pthread_join(worker,NULL)==0);CHECK(!stun.result);CHECK(chiaki_time_now_monotonic_ms()-begin<500);
    close(listener);close(stun.sock);chiaki_holepunch_session_fini(s);
    puts("PSN lifecycle passed: notification parsing, allocation failure, cancellation, channel end, socket transfer, joined worker; no external network");
    return 0;
}
