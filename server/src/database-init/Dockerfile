FROM postgres:17-alpine

COPY pgvector/init.sql /opt/dvizh/vector.sql
COPY database-init/init.sh /opt/dvizh/init.sh

ENTRYPOINT ["/bin/sh", "/opt/dvizh/init.sh"]
