"""Build and run a local Zig + DaisySP C++ interoperability check."""
from pathlib import Path
import os
import platform
import shutil
import subprocess
import sys

sdk = Path(sys.argv[1]).resolve()
out = Path("zig-out/daisysp")
out.mkdir(parents=True, exist_ok=True)
if not (sdk/"LICENSE").is_file() or not (sdk/"Source/Filters/svf.cpp").is_file():
    sys.exit("Expected a DaisySP checkout with LICENSE and Source/Filters/svf.cpp")
shutil.copyfile(sdk/"LICENSE",out/"DaisySP-LICENSE.txt")
# The Zig native object targets this machine. A locally installed older
# Apple SDK can otherwise select a different deployment target for C++.
if sys.platform == "darwin":
    os.environ.setdefault("MACOSX_DEPLOYMENT_TARGET", platform.mac_ver()[0])
subprocess.run([os.environ.get("CXX","c++"), "-std=c++17", "-O2", "daisysp.cpp",
                "-I"+str(sdk/"Source/Filters"), "-I"+str(sdk/"Source/Utility"),
                sdk/"Source/Filters/svf.cpp", sys.argv[2], "-o", out/"example"],check=True)
subprocess.run([out/"example"],check=True)
