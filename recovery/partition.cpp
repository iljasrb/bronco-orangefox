// SPDX-License-Identifier: GPL-3.0-or-later

#include <sys/mount.h>

#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/properties.h>

#include "partitions.hpp"

namespace {

// True while userdata is held by the metadata-encryption dm-default-key
// mapping. mkfs.f2fs cannot take a block device the kernel still maps, so
// formatting in this state always fails with "In use by the system!".
// Checked two ways: /data mounted on a dm device, or a dm device named
// "userdata" existing at all (mapped but not mounted yet).
bool DataIsDmMapped() {
    std::string name;
    for (int i = 0;; ++i) {
        const std::string path =
            "/sys/block/dm-" + std::to_string(i) + "/dm/name";
        if (!android::base::ReadFileToString(path, &name)) break;
        while (!name.empty() && (name.back() == '\n' || name.back() == '\r'))
            name.pop_back();
        if (name == "userdata") return true;
    }
    std::string mounts;
    if (!android::base::ReadFileToString("/proc/mounts", &mounts)) return false;
    std::istringstream stream(mounts);
    std::string line;
    while (std::getline(stream, line)) {
        std::istringstream fields(line);
        std::string source, mount_point;
        if (fields >> source >> mount_point && mount_point == "/data") {
            return source.rfind("/dev/block/dm-", 0) == 0 ||
                   line.find("dm-default-key") != std::string::npos;
        }
    }
    return false;
}

class BroncoPartition final : public BasePartition {
  public:
    bool PreWipeEncryption() override {
        if (!DataIsDmMapped()) return true;

        // Defer the format to the next recovery boot: format-pending.sh
        // mark records the request on /metadata and this session restarts.
        // crypto-start.sh then runs its take step before the crypto chain
        // recreates the dm-default-key mapping, formats raw userdata (the
        // AOSP way: discard only, vold creates the filesystem), and makes
        // /metadata a fresh filesystem. Returning false aborts the mkfs
        // attempt in this session; the restart supersedes the error.
        LOG(INFO) << "bronco: Format Data deferred to next recovery boot "
                     "(userdata held by dm-default-key)";
        if (std::system("/system/bin/format-pending.sh mark") != 0) {
            LOG(ERROR) << "bronco: could not record pending format request";
            return true;  // fall through: mkfs will fail with a clear error
        }
        android::base::SetProperty("ctl.restart", "recovery");
        return false;
    }
};

}  // namespace

BasePartition* make_partition() {
    return new BroncoPartition();
}
