# syntax=docker/dockerfile:1
# nginx mainline from verified source. Build stage on Debian 13 (its packages are build tools only); final stage on
# Debian 13 distroless without OpenSSL, carrying only what the build produced. Versions: sources.lock.
ARG BUILDER=docker.io/library/debian:13@sha256:3cda3ca472ce45507a5109c6a3907093e24d9ae67d55954c9a07a45665dafba2
ARG BASE=gcr.io/distroless/base-nossl-debian13:nonroot@sha256:a6d287ece9070d33e24682f426e24c95f3ee30ca5a5ffc0826d6be87aba0441b

FROM ${BUILDER} AS build
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential ca-certificates curl gnupg gpgv perl cmake \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY sources.lock ./
COPY keys/ keys/
COPY scripts/fetch-sources.sh scripts/
RUN scripts/fetch-sources.sh /src/dl
RUN set -eu; . ./sources.lock; for n in NGINX OPENSSL PCRE2 ZLIB LUAJIT LUA_NGINX_MODULE LUA_RESTY_CORE \
      LUA_RESTY_LRUCACHE LUA_CJSON NGX_BROTLI BROTLI CS_NGINX_BOUNCER; do \
      mkdir -p "/src/$n" && tar -xzf "/src/dl/$n.tar.gz" -C "/src/$n" --strip-components=1; done; \
    rmdir /src/NGX_BROTLI/deps/brotli 2>/dev/null || rm -rf /src/NGX_BROTLI/deps/brotli; \
    ln -s /src/BROTLI /src/NGX_BROTLI/deps/brotli; \
    # module directories under their project names, so `nginx -V` says which modules are built in
    ln -s /src/NGX_BROTLI /src/ngx_brotli; ln -s /src/LUA_NGINX_MODULE /src/lua-nginx-module

# LuaJIT (OpenResty branch) into /usr/local; nginx links it dynamically.
RUN make -C /src/LUAJIT -j"$(nproc)" PREFIX=/usr/local && make -C /src/LUAJIT install PREFIX=/usr/local

# Brotli library for ngx_brotli (static, from its own release).
RUN cmake -S /src/BROTLI -B /src/BROTLI/out -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
      -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DCMAKE_INSTALL_PREFIX=/src/BROTLI/out/installed \
    && cmake --build /src/BROTLI/out -j"$(nproc)" --target brotlienc brotlicommon

RUN set -eu; cd /src/NGINX; \
    LUAJIT_LIB=/usr/local/lib LUAJIT_INC="$(echo /usr/local/include/luajit-2.1)" ./configure \
      --prefix=/etc/nginx --sbin-path=/usr/sbin/nginx --conf-path=/etc/nginx/nginx.conf \
      --pid-path=/tmp/nginx.pid --lock-path=/tmp/nginx.lock \
      --error-log-path=stderr --http-log-path=/var/log/nginx/access.log \
      --http-client-body-temp-path=/tmp/nginx/client_body --http-proxy-temp-path=/tmp/nginx/proxy \
      --http-fastcgi-temp-path=/tmp/nginx/fastcgi --http-uwsgi-temp-path=/tmp/nginx/uwsgi \
      --http-scgi-temp-path=/tmp/nginx/scgi \
      --with-openssl=/src/OPENSSL --with-openssl-opt='no-shared no-tests' \
      --with-pcre=/src/PCRE2 --with-pcre-jit --with-zlib=/src/ZLIB \
      --with-http_ssl_module --with-http_v2_module --with-http_v3_module --with-http_realip_module \
      --with-http_stub_status_module --with-http_gzip_static_module --with-threads --with-file-aio \
      --with-compat \
      --add-module=/src/lua-nginx-module --add-module=/src/ngx_brotli \
      --with-cc-opt='-O2 -fstack-protector-strong -D_FORTIFY_SOURCE=2 -fPIC' \
      --with-ld-opt='-Wl,-rpath,/usr/local/lib -Wl,-z,relro -Wl,-z,now -Wl,-E -pie'; \
    make -j"$(nproc)" && make install

# Lua libraries: lua-resty-core and lrucache, cjson (C module, against LuaJIT), the CrowdSec bouncer.
RUN set -eu; make -C /src/LUA_RESTY_CORE install LUA_LIB_DIR=/usr/local/lib/lua PREFIX=/usr/local; \
    make -C /src/LUA_RESTY_LRUCACHE install LUA_LIB_DIR=/usr/local/lib/lua PREFIX=/usr/local; \
    make -C /src/LUA_CJSON LUA_INCLUDE_DIR=/usr/local/include/luajit-2.1 && \
    install -D -m 0755 /src/LUA_CJSON/cjson.so /usr/local/lib/lua/5.1/cjson.so; \
    cp -r /src/CS_NGINX_BOUNCER/lua-mod/lib/. /usr/local/lib/lua/; \
    cp -r /src/CS_NGINX_BOUNCER/lua-mod/templates /usr/local/lib/lua/templates

# Runtime tree, owned by uid 8001 where nginx writes.
RUN set -eu; mkdir -p /out/etc/nginx/conf.d /out/etc/crowdsec/bouncers /out/var/log/nginx /out/tmp/nginx /out/usr/sbin \
      /out/usr/local/lib; \
    cp /usr/sbin/nginx /out/usr/sbin/; cp -a /usr/local/lib/libluajit-5.1.so* /usr/local/lib/lua /out/usr/local/lib/; \
    cp /src/NGINX/conf/mime.types /out/etc/nginx/; \
    # libcrypt (glibc's crypt() moved out of libc) and libgcc_s (LuaJIT unwinding) are not in the distroless base
    # without OpenSSL: copy them with their package records, the way distroless records packages, so scanners still
    # see their versions. (The `cc` variant has libgcc but also the distribution's OpenSSL, which nginx does not use.)
    mkdir -p /out/usr/lib/x86_64-linux-gnu /out/var/lib/dpkg/status.d; \
    for pkg in libcrypt1 libgcc-s1; do \
      dpkg-query -s "$pkg" > "/out/var/lib/dpkg/status.d/$pkg"; \
      dpkg-query -L "$pkg" | grep -E '/lib/x86_64-linux-gnu/lib[^/]+\.so' | xargs -I{} cp -a {} /out/usr/lib/x86_64-linux-gnu/; \
    done; \
    chown -R 8001:8001 /out/var/log/nginx /out/tmp/nginx; chmod 1777 /out/tmp
COPY conf/nginx.conf conf/crowdsec.conf /out/etc/nginx/
COPY conf/conf.d/ /out/etc/nginx/conf.d/
COPY conf/crowdsec-nginx-bouncer.conf /out/etc/crowdsec/bouncers/

FROM ${BASE}
COPY --from=build /out/ /
USER 8001:8001
EXPOSE 8080 8443
STOPSIGNAL SIGQUIT
ENTRYPOINT ["/usr/sbin/nginx"]
CMD ["-g", "daemon off;"]
