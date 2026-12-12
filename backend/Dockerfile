FROM php:8.3-apache

# Ekstensi MySQL + mod_rewrite untuk router single-entry.
RUN docker-php-ext-install mysqli pdo pdo_mysql \
    && a2enmod rewrite

# Document root diarahkan ke folder public/ (hanya index.php yang terekspos).
ENV APACHE_DOCUMENT_ROOT=/var/www/html/public
RUN sed -ri -e 's!/var/www/html!${APACHE_DOCUMENT_ROOT}!g' /etc/apache2/sites-available/*.conf \
    && sed -ri -e 's!/var/www/!${APACHE_DOCUMENT_ROOT}!g' /etc/apache2/apache2.conf /etc/apache2/conf-available/*.conf

# Batas upload gambar daun (5 MB) + margin multipart.
RUN printf 'upload_max_filesize=8M\npost_max_size=12M\n' \
    > /usr/local/etc/php/conf.d/uploads.ini

COPY . /var/www/html

# Folder fallback penyimpanan lokal bila Cloudinary tidak dikonfigurasi.
RUN mkdir -p /var/www/html/public/uploads/scans \
    /var/www/html/storage/uploads/scans \
    /var/www/html/storage/logs \
    && chown -R www-data:www-data /var/www/html/public/uploads /var/www/html/storage

EXPOSE 80
