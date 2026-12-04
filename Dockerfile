FROM dart:stable
WORKDIR /app
COPY pubspec.yaml ./
RUN dart pub get
COPY . .
RUN dart compile exe bin/server.dart -o /app/turuf_server
EXPOSE 10000
CMD ["/app/turuf_server"]
