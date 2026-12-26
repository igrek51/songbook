FROM python:3.12-slim-bullseye

WORKDIR /src

COPY requirements.txt setup.py /src/
RUN pip install --no-cache-dir -r /src/requirements.txt

COPY crude/. /src/crude/
RUN pip install --no-cache-dir --no-deps -e /src/

RUN mkdir -p /src/db /src/static/app && chmod 0777 /src/db && chmod a+x /src/crude/djangoapp/migrate.sh

COPY static/. /src/static/

ENV DEBUG=false
ENV DJANGO_SETTINGS_MODULE="crude.djangoapp.settings"
CMD ["/bin/sh", "-c", "/src/crude/djangoapp/migrate.sh && python -u crude/main.py"]

EXPOSE 8000
STOPSIGNAL SIGTERM
ARG RELEASE_VERSION=dev
ARG GIT_VERSION=dev
ENV RELEASE_VERSION=${RELEASE_VERSION}
ENV GIT_VERSION=${GIT_VERSION}
