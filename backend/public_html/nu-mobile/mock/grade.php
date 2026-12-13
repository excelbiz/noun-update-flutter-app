<?php
declare(strict_types=1);
/**
 * NOUN Update mock answer helpers.
 * Both the displayed option and the answer key are resolved against the
 * ORIGINAL order of options in the question snapshot.
 * No database migration is required.
 */

function nuQuizNormalise(string $value): string
{
    $value = html_entity_decode($value, ENT_QUOTES | ENT_HTML5, 'UTF-8');
    $value = str_replace("\xC2\xA0", ' ', $value);
    $collapsed = preg_replace('/\s+/u', ' ', trim($value));
    $value = $collapsed !== null ? $collapsed : trim($value);
    return function_exists('mb_strtolower') ? mb_strtolower($value, 'UTF-8') : strtolower($value);
}

/** @return list<string>|null */
function nuQuizOptions(array $question): ?array
{
    $raw = $question['options'] ?? null;
    $options = is_array($raw) ? $raw : (is_string($raw) ? json_decode($raw, true) : null);
    if (!is_array($options) || count($options) < 2 || count($options) > 26) {
        return null;
    }
    $out = [];
    foreach (array_values($options) as $option) {
        if (!is_string($option) && !is_numeric($option)) {
            return null;
        }
        $out[] = (string) $option;
    }
    return $out;
}

/**
 * Resolve either a letter (a-d etc), 'Option B', or exact option text.
 * A full-text match must be unique; duplicate identical choices are rejected.
 * @param list<string> $options
 */
function nuQuizResolveOption(array $options, string $value): ?int
{
    $value = trim($value);
    if ($value === '') {
        return null;
    }

    // Letter keys are the original quiz_display.php / quiz_autosave.php format.
    if (preg_match('/^(?:option\s+)?([a-z])(?:[.):])?$/i', $value, $match)) {
        $index = ord(strtolower($match[1])) - 97;
        return array_key_exists($index, $options) ? $index : null;
    }

    $needle = nuQuizNormalise($value);
    $found = [];
    foreach ($options as $index => $option) {
        if (nuQuizNormalise($option) === $needle) {
            $found[] = $index;
        }
    }
    return count($found) === 1 ? $found[0] : null;
}

function nuQuizQuestionType(array $question): string
{
    $type = preg_replace('/[\s_]+/', '-', strtolower(trim((string)($question['question_type'] ?? ''))));
    return in_array($type, ['fill', 'fill-in', 'fill-in-blank', 'fill-in-the-blank', 'fill-in-the-blanks',
        'fill-the-gap', 'fitb', 'fib', 'blank', 'short', 'short-answer', 'text'], true) ? 'fill-in' : (string)$type;
}

/** Check the student response BEFORE saving it, without trusting the browser's answer key. */
function nuQuizValidateResponse(array $question, string $value): ?string
{
    $type = nuQuizQuestionType($question);
    if ($value === '') {
        return '';
    }
    if ($type === 'mcq') {
        $options = nuQuizOptions($question);
        $index = $options === null ? null : nuQuizResolveOption($options, $value);
        return $index === null ? null : chr(97 + $index);
    }
    if ($type === 'fill-in') {
        return strlen($value) <= 2000 ? $value : null;
    }
    return null;
}

/** @return array<string, mixed> */
function nuQuizGradeQuestion(array $question, ?string $response): array
{
    $type = nuQuizQuestionType($question);
    $key = trim((string) ($question['answer'] ?? ''));
    $base = [
        'status' => 'needs_review',
        'is_correct' => false,
        'counted' => false,
        'correct_letter' => null,
        'correct_text' => null,
        'user_letter' => null,
        'user_text' => null,
        'issue' => null,
    ];

    if ($type === 'mcq') {
        $options = nuQuizOptions($question);
        if ($options === null) {
            $base['issue'] = 'Invalid or missing MCQ options';
            return $base;
        }
        // Repeated identical option texts are ambiguous regardless of position.
        $normalised = array_map('nuQuizNormalise', $options);
        if (count(array_unique($normalised)) !== count($normalised)) {
            $base['issue'] = 'Duplicate MCQ option texts';
            return $base;
        }
        // Ambiguous single-letter answer keys need human review: e.g. the
        // stored key "B" might mean option B or an option whose full text is "B".
        $ambiguousLetterKey = false;
        if (preg_match('/^[a-z]$/i', $key)) {
            $letterIndex = ord(strtolower($key)) - 97;
            foreach ($options as $index => $option) {
                if ($index !== $letterIndex && nuQuizNormalise($option) === nuQuizNormalise($key)) {
                    $ambiguousLetterKey = true;
                    break;
                }
            }
        }
        if ($ambiguousLetterKey) {
            $base['issue'] = 'Ambiguous single-letter answer key; administrator must confirm meaning';
            return $base;
        }
        $correctIndex = nuQuizResolveOption($options, $key);
        if ($correctIndex === null) {
            $base['issue'] = 'Correct answer does not match any option';
            return $base;
        }
        $base['correct_letter'] = strtoupper(chr(97 + $correctIndex));
        $base['correct_text'] = $options[$correctIndex];
        $base['counted'] = true;
        $base['issue'] = null;
        if ($response === null || trim($response) === '') {
            $base['status'] = 'unanswered';
            return $base;
        }
        $userIndex = nuQuizResolveOption($options, $response);
        if ($userIndex === null) {
            $base['status'] = 'needs_review';
            $base['counted'] = false;
            $base['issue'] = 'Saved student response is not one of the available options';
            return $base;
        }
        $base['user_letter'] = strtoupper(chr(97 + $userIndex));
        $base['user_text'] = $options[$userIndex];
        $base['is_correct'] = $userIndex === $correctIndex;
        $base['status'] = $base['is_correct'] ? 'correct' : 'incorrect';
        return $base;
    }

    if ($type === 'fill-in') {
        if ($key === '') {
            $base['issue'] = 'Missing fill-in answer key';
            return $base;
        }
        $base['counted'] = true;
        $base['correct_text'] = $key;
        $base['user_text'] = $response;
        if ($response === null || trim($response) === '') {
            $base['status'] = 'unanswered';
            return $base;
        }
        // Keep fill-in rules intentionally conservative. Synonyms need editorial review.
        $base['is_correct'] = nuQuizNormalise($key) === nuQuizNormalise($response);
        $base['status'] = $base['is_correct'] ? 'correct' : 'incorrect';
        return $base;
    }

    $base['issue'] = 'Unsupported question type';
    return $base;
}
