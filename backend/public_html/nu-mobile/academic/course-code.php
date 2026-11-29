<?php
declare(strict_types=1);

function nu_exact_course_code(mixed $value): ?string
{
    if (!is_string($value) || strlen($value)>80) return null;
    $code = strtoupper(str_replace(' ', '', trim($value)));
    if (strlen($code)>32 || !preg_match('/^(?:[A-Z0-9]{1,10}-)*[A-Z]{2,8}[0-9]{3}[A-Z0-9]{0,5}(?:[-_][A-Z0-9]{1,10})*$/D', $code)) return null;
    return $code;
}
