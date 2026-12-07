# The weather service for offline runs and tests: replays a recorded Open-Meteo forecast over HTTP
# (see server.py). The application reaches it at http://weather:8080 inside the Compose network.
FROM python:3.12-slim
WORKDIR /srv
COPY server.py open-meteo-harrisburg.json ./
USER nobody
EXPOSE 8080
CMD ["python", "-u", "server.py"]
