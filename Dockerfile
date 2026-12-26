FROM ubuntu:20.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    bc bison build-essential ccache curl flex g++-multilib gcc-multilib git git-lfs gnupg gperf \
    imagemagick lib32ncurses5-dev lib32readline-dev lib32z1-dev libelf-dev liblz4-tool libncurses5 \
    libncurses5-dev libsdl1.2-dev libssl-dev libxml2 libxml2-utils lzop pngcrush rsync schedtool \
    squashfs-tools xsltproc zip zlib1g-dev python2 python3 python-is-python3 openjdk-11-jdk-headless \
    ca-certificates unzip sudo locales cpio kmod && \
    curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o /usr/local/bin/repo && \
    chmod +x /usr/local/bin/repo && locale-gen en_US.UTF-8 && rm -rf /var/lib/apt/lists/*
ARG UID=1000
ARG GID=1000
RUN groupadd -g "$GID" builder && useradd -m -u "$UID" -g "$GID" -s /bin/bash builder
ENV LANG=en_US.UTF-8 USE_CCACHE=1 CCACHE_EXEC=/usr/bin/ccache CCACHE_DIR=/ccache
USER builder
RUN git config --global user.name builder && git config --global user.email builder@localhost && git config --global color.ui false
WORKDIR /src
