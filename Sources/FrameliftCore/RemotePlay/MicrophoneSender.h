// SPDX-License-Identifier: AGPL-3.0-only
#pragma once
#include <chiaki/session.h>
#include <chiaki/opusencoder.h>

namespace framelift::remoteplay {
inline void sendMicrophoneIfActive(ChiakiStreamConnection& stream, ChiakiOpusEncoder& encoder, int16_t* samples) noexcept {
    if(chiaki_mutex_lock(&stream.feedback_sender_mutex)!=CHIAKI_ERR_SUCCESS)return;
    // Teardown clears this flag under the same lock before closing Takion.
    if(stream.feedback_sender_active)chiaki_opus_encoder_frame(samples,&encoder);
    chiaki_mutex_unlock(&stream.feedback_sender_mutex);
}
}
