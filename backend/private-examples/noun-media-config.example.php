<?php
// Copy outside public_html as noun-media-config.php (or configure NU_MEDIA_CONFIG_FILE).
// File permission 0600. Never commit or upload to a public directory.
return [
    'cloudflare_account_id' => '',
    'cloudflare_api_token' => '',
    'cloudflare_customer_host' => '', // e.g. customer-xxxxxxxx.cloudflarestream.com (no https://)
    'image_dir' => '', // absolute path to an existing writable directory outside public_html
];
