# syntax=docker/dockerfile:1

FROM ghcr.io/cirruslabs/flutter:stable

ENV PUB_CACHE=/opt/pub-cache \
    GRADLE_USER_HOME=/opt/gradle

WORKDIR /app

RUN mkdir -p /opt/pub-cache /opt/gradle \
    && flutter config --no-analytics \
    && yes | flutter doctor --android-licenses >/dev/null 2>&1 || true

COPY pubspec.yaml pubspec.lock ./
COPY plugins ./plugins

RUN flutter pub get
