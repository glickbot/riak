# Build Stage
FROM erlang:26 AS builder

# Install build dependencies
RUN apt-get update && apt-get install -y \
    build-essential \
    git \
    libpam0g-dev \
    cmake \
    clang \
    && rm -rf /var/lib/apt/lists/*

# Set working directory
WORKDIR /build

# Copy source code
COPY . .

# Build Riak release
RUN make rel

# Runtime Stage
FROM debian:bookworm-slim

# Install runtime dependencies
RUN apt-get update && apt-get install -y \
    libc6 \
    libssl3 \
    libncurses6 \
    sudo \
    curl \
    iproute2 \
    procps \
    iputils-ping \
    net-tools \
    && rm -rf /var/lib/apt/lists/*

# Set environment variables
ENV RIAK_VERSION=3.4.0 \
    RIAK_PATH=/opt/riak \
    RIAK_USER=riak \
    RIAK_GROUP=riak \
    PATH=/opt/riak/bin:$PATH

# Create riak user and directories
RUN groupadd -r ${RIAK_GROUP} && useradd -r -g ${RIAK_GROUP} ${RIAK_USER} \
    && mkdir -p ${RIAK_PATH} \
    && chown -R ${RIAK_USER}:${RIAK_GROUP} ${RIAK_PATH}

# Copy the build output from the builder stage
COPY --from=builder /build/rel/riak ${RIAK_PATH}

# Set permissions
RUN chown -R ${RIAK_USER}:${RIAK_GROUP} ${RIAK_PATH}

# Working directory
WORKDIR ${RIAK_PATH}

# Expose ports
# 8087: Protocol Buffers
# 8098: HTTP
# 4369: EPMD
# 6000-6100: Handoff/Inter-node
EXPOSE 8087 8098 4369 6000-6100

# Copy entrypoint script
COPY docker-entrypoint.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

# Use riak user
USER ${RIAK_USER}

ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["riak"]
