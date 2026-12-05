// SPDX-License-Identifier: AGPL-3.0-only
// Offline fixtures: no engine, microphone or console is started.
#include "../Sources/FrameliftCore/Bridge.cpp"
#include <chiaki/opusencoder.h>
#include <latch>
#include <cstdio>
#include <cstdlib>

static std::latch encoding(1), releaseEncoding(1);
static int packets = 0;
static void testEncode(int16_t*, ChiakiOpusEncoder*) {
    ++packets;
    encoding.count_down();
    releaseEncoding.wait();
}
#define chiaki_opus_encoder_frame testEncode
#define sendMicrophoneIfActive testSendMicrophoneIfActive
#include "../Sources/FrameliftCore/RemotePlay/MicrophoneSender.h"
#undef chiaki_opus_encoder_frame
#undef sendMicrophoneIfActive
#define CHECK(test) do { if(!(test)){std::fprintf(stderr,"microphone failure at line %d: %s\n",__LINE__,#test);std::exit(1);} } while(0)

int main() {
    VRSession session;
    vr_session_set_microphone(&session,true,1);
    std::array<int16_t,VR_MICROPHONE_SAMPLES> samples{};
    // Hold the consumer idle while a complete 400 ms tap callback is queued.
    for(int i=0;i<40;++i){samples.fill(i);vr_session_submit_microphone(&session,samples.data(),samples.size());}
    CHECK(session.microphoneCount==40);
    for(int i=0;i<40;++i)CHECK(session.microphoneBlocks[i].front()==i);
    vr_session_set_microphone(&session,false,2);
    CHECK(session.microphoneCount==0);
    vr_session_submit_microphone(&session,samples.data(),samples.size());
    CHECK(session.microphoneCount==0);

    ChiakiStreamConnection stream{};
    ChiakiOpusEncoder encoder{};
    CHECK(chiaki_mutex_init(&stream.feedback_sender_mutex,false)==CHIAKI_ERR_SUCCESS);
    stream.feedback_sender_active=true;
    std::thread sender([&]{testSendMicrophoneIfActive(stream,encoder,samples.data());});
    encoding.wait();
    CHECK(chiaki_mutex_trylock(&stream.feedback_sender_mutex)!=CHIAKI_ERR_SUCCESS);
    std::atomic<bool> closed=false;
    std::thread teardown([&]{
        CHECK(chiaki_mutex_lock(&stream.feedback_sender_mutex)==CHIAKI_ERR_SUCCESS);
        stream.feedback_sender_active=false;
        closed=true;
        chiaki_mutex_unlock(&stream.feedback_sender_mutex);
    });
    CHECK(!closed);
    releaseEncoding.count_down();
    sender.join();teardown.join();
    CHECK(closed&&packets==1);
    testSendMicrophoneIfActive(stream,encoder,samples.data());
    CHECK(packets==1);
    CHECK(chiaki_mutex_fini(&stream.feedback_sender_mutex)==CHIAKI_ERR_SUCCESS);
    std::puts("microphone passed: full tap burst retained; send holds transport lifetime guard; no send after teardown");
}
