FROM postgres:17-alpine
RUN apk add --no-cache python3 py3-boto3 py3-psycopg2
WORKDIR /app
COPY databases.py transfer.py ./
ENTRYPOINT ["python3", "-B", "transfer.py"]
