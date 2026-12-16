FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

RUN groupadd -r velocart && useradd -r -g velocart velocart

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY simulate_orders.py .

USER velocart

CMD ["python", "simulate_orders.py"]
