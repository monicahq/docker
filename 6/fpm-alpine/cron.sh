#!/bin/sh
set -eu

# schedule:work stays in the foreground and runs schedule:run every minute.
exec php /var/www/html/artisan schedule:work >/proc/1/fd/1 2>/proc/1/fd/2
