FROM python:3.12-slim

WORKDIR /app

# Install system dependencies
RUN apt-get update && \
    apt-get install -y --no-install-recommends build-essential && \
    rm -rf /var/lib/apt/lists/*

# Copy dependency file first (better Docker cache)
COPY requirements.txt .

# Install Python dependencies
RUN pip install --no-cache-dir -r requirements.txt

# Copy application source
COPY . .

EXPOSE 8000

# No HEALTHCHECK: Kubernetes probes supersede it, and two systems disagreeing
# about container health is worse than one.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0"]