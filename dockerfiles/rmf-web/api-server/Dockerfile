ARG ROS_DISTRO="jazzy"
# must be an image built from rmf-deployment/builder
# The BUILDER ARG must be an image derived from dockerfiles/builder/Dockerfile
ARG BUILDER=ghcr.io/open-rmf/rmf_deployment_template/rmf-deployment/builder
FROM $BUILDER AS rmf

ARG RMF_INTERNAL_MSGS_COMMIT="main"
ARG RMF_BUILDING_MAP_MSGS_COMMIT="main"

# fetch sources
RUN mkdir -p /ws && cd /ws \
  && curl -sL https://github.com/open-rmf/rmf_internal_msgs/archive/$RMF_INTERNAL_MSGS_COMMIT.tar.gz -o rmf_internal_msgs.tar.gz \
  && curl -sL https://github.com/open-rmf/rmf_building_map_msgs/archive/$RMF_BUILDING_MAP_MSGS_COMMIT.tar.gz -o rmf_building_map_msgs.tar.gz \
  && mkdir -p /ws/src/rmf/rmf_internal_msgs && tar zxf rmf_internal_msgs.tar.gz -C /ws/src/rmf/rmf_internal_msgs --strip-components=1 && rm rmf_internal_msgs.tar.gz \
  && mkdir -p /ws/src/rmf/rmf_building_map_msgs && tar zxf rmf_building_map_msgs.tar.gz -C /ws/src/rmf/rmf_building_map_msgs --strip-components=1 && rm rmf_building_map_msgs.tar.gz

# install dependencies
RUN cd /ws \
  && apt update && apt upgrade -y \
  && rosdep update --rosdistro $ROS_DISTRO \
  && rosdep install --from-paths src --ignore-src --rosdistro $ROS_DISTRO

# build rmf
RUN cd /ws \
  && . /opt/ros/$ROS_DISTRO/setup.sh \
  && colcon build --merge-install --cmake-args -DCMAKE_BUILD_TYPE=Release
# jazzy does not have `local` unlike humble, docker will fail when we try to copy a directory
# that doesn't exist so we make an empty `local`.
RUN mkdir -p /ws/install/local

FROM rmf AS api_server

ARG RMF_WEB_REPO="https://github.com/openkubes/rmf-web"
ARG RMF_WEB_COMMIT="main"

ENV PNPM_HOME=/root/.local/share/pnpm
ENV PATH="$PNPM_HOME/nodejs/bin:$PNPM_HOME/bin:$PNPM_HOME:$PATH"

# pin pnpm to v9 (project uses legacy pnpm config format incompatible with v10+)
ENV PNPM_VERSION=9.15.5

# install pnpm
RUN curl -fsSL https://get.pnpm.io/install.sh | bash -

# setup pnpm and install node
RUN pnpm config set unsafe-perm \
  && pnpm env use --global 20

RUN apt update && apt install -y python3-pip python3-venv

# ensure pipenv uses .venv in project root (under /ws/, preserved by Docker COPY)
ENV PIPENV_VENV_IN_PROJECT=1

# fetch sources
RUN mkdir -p /ws \
  && curl -sL $RMF_WEB_REPO/archive/$RMF_WEB_COMMIT.tar.gz -o rmf_web.tar.gz \
  && tar zxf rmf_web.tar.gz -C /ws --strip-components=1

# build api-server
RUN cd /ws \
  && pnpm install --no-frozen-lockfile -w --filter api-server... \
  && cd packages/api-server \
  && ../../.venv/bin/pip install "prometheus-fastapi-instrumentator~=7.0"

FROM docker.io/library/ros:$ROS_DISTRO-ros-core

RUN apt update && apt install -y python3-pip ros-$ROS_DISTRO-rmw-cyclonedds-cpp

# according to rosdep, the messages have no deps so we can just copy the files directly in!
# this reduces the image size by ~50%.
COPY --from=rmf /ws/install/include /opt/ros/$ROS_DISTRO/include
COPY --from=rmf /ws/install/lib /opt/ros/$ROS_DISTRO/lib
COPY --from=rmf /ws/install/local /opt/ros/$ROS_DISTRO/local
COPY --from=rmf /ws/install/share /opt/ros/$ROS_DISTRO/share

# Copy over ws alongside the python virtual environment
RUN mkdir /ws
COPY --from=api_server /ws /ws

# ensure pipenv uses .venv in project root (carried over via Docker COPY, needs ENV at runtime)
ENV PIPENV_VENV_IN_PROJECT=1

# cleanup
RUN rm -rf \
    /var/lib/apt/lists \
    /dist

WORKDIR /ws/packages/api-server
ENTRYPOINT ["bash", "-c", ". /opt/ros/$ROS_DISTRO/setup.bash && ../../.venv/bin/pipenv run python -m api_server"]
