# installed on ubuntu on Pi5 including:

    - disable power saving mode
    - installed docker
    - sudo apt install -y usbutils
    - sudo apt install -y v4l-utils
    - sudo usermod -aG video $USER
    - sudo apt install -y alsa-utils

    - echo '[ ! -f /proc/sys/fs/binfmt_misc/qemu-aarch64 ] && docker run --privileged --rm tonistiigi/binfmt --install arm64 >/dev/null 2>&1' >> ~/.bashrc
    - removed string console=serial0,115200 or console=ttyAMA0,115200 in /boot/firmware/cmdline.txt
    - sudo usermod -aG dialout $USER
    - sudo usermod -aG audio $USER
    - sudo usermod -aG video $USER


