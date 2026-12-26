from django.shortcuts import redirect
from django.urls import path
from django.contrib import admin

from crude.djangoapp.staticfiles import staticfiles_urlpatterns

urlpatterns = [
    path('', lambda req: redirect('admin/')),
    path('admin/', admin.site.urls),
] + staticfiles_urlpatterns()
