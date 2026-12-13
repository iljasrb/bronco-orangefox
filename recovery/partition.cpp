// SPDX-License-Identifier: GPL-3.0-or-later

#include <dirent.h>
#include <sys/mount.h>

#include <cstdio>

#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/properties.h>

#include "gui/gui.hpp"
#include "partitions.hpp"

namespace {

void LogPreWipe(const std::string& line) {
    if (FILE* f = std::fopen("/tmp/prewipe.log", "a")) {
        std::fprintf(f, "%s\n", line.c_str());
        std::fclose(f);
    }
    LOG(INFO) << "bronco: " << line;
}

// True while userdata is held by the metadata-encryption dm-default-key
// mapping. mkfs.f2fs cannot take a block device the kernel still maps, so
// formatting in this state always fails with "In use by the system!".
// Checked two ways: a dm device named "userdata" exists (mapped, mounted
// or not), or /data is mounted on a dm device.
bool DataIsDmMapped() {
    if (DIR* dir = ::opendir("/sys/block")) {
        while (const dirent* entry = ::readdir(dir)) {
            const std::string name(entry->d_name);
            if (name.rfind("dm-", 0) != 0) continue;
            std::string dm_name;
            if (!android::base::ReadFileToString(
                    "/sys/block/" + name + "/dm/name", &dm_name)) {
                continue;
            }
            while (!dm_name.empty() &&
                   (dm_name.back() == '\n' || dm_name.back() == '\r')) {
                dm_name.pop_back();
            }
            if (dm_name == "userdata") {
                ::closedir(dir);
                return true;
            }
        }
        ::closedir(dir);
    }
    std::string mounts;
    if (!android::base::ReadFileToString("/proc/mounts", &mounts)) return false;
    std::istringstream stream(mounts);
    std::string line;
    while (std::getline(stream, line)) {
        std::istringstream fields(line);
        std::string source, mount_point;
        if (fields >> source >> mount_point && mount_point == "/data") {
            const bool mapped = source.rfind("/dev/block/dm-", 0) == 0 ||
                                line.find("dm-default-key") != std::string::npos;
            LogPreWipe("guard: /data source=" + source +
                       (mapped ? " mapped" : " not mapped"));
            return mapped;
        }
    }
    LogPreWipe("guard: /data not mounted and no userdata dm device");
    return false;
}

class BroncoPartition final : public BasePartition {
  public:
    bool PreWipeEncryption() override {
        LogPreWipe("PreWipeEncryption entered");
        if (!DataIsDmMapped()) {
            LogPreWipe("guard false: proceeding with in-session mkfs");
            return true;
        }

        // Defer the format to the next recovery boot: format-pending.sh
        // mark records the request on /metadata and this session restarts.
        // crypto-start.sh then runs its take step before the crypto chain
        // recreates the dm-default-key mapping, formats raw userdata (the
        // AOSP way: discard only, vold creates the filesystem), and makes
        // /metadata a fresh filesystem. Returning false aborts the mkfs
        // attempt in this session; the restart supersedes the error.
        LogPreWipe("guard true: deferring format to next boot (mark)");
        const int rc = std::system("/system/bin/format-pending.sh mark");
        LogPreWipe("format-pending mark rc=" + std::to_string(rc));
        if (rc != 0) {
            return true;  // fall through: mkfs will fail with a clear error
        }
        gui_warn("format_pending_restart=Format recorded. Recovery will restart to complete it - do not interrupt.");
        android::base::SetProperty("ctl.restart", "recovery");
        return false;
    }
};

}  // namespace

BasePartition* make_partition() {
    return new BroncoPartition();
}
