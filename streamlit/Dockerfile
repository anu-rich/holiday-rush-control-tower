# Streamlit app that reads IRIS BI through the IRIS BI REST API (see app.py). It reaches IRIS through
# the Web Gateway service of docker-compose.yml.
FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1 PYTHONPATH=/app
WORKDIR /app
COPY requirements.txt ./
RUN pip install -r requirements.txt
COPY . .
USER nobody
ENV HOME=/tmp
EXPOSE 8501
CMD ["streamlit", "run", "app.py"]
