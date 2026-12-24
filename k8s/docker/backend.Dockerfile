FROM python:3.12-slim

WORKDIR /app

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    FLASK_APP=run.py

COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY guess ./guess
COPY repository ./repository
COPY run.py ./

EXPOSE 5000

CMD ["flask", "run", "--host=0.0.0.0", "--port=5000"]
