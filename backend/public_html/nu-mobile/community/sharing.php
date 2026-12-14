<?php
declare(strict_types=1);

/** Community posts and chats use the same approved NOUN websites. */
final class NuCommunitySharing
{
    private const FIRST_PARTY=['nou.edu.ng','noun.edu.ng','nounupdate.com'];
    private const APPROVED_HOSTS=[
        'nouonline.net','www.nouonline.net','admissions.nouonline.net','mylearningspace.nouedu2.net',
    ];

    public static function check(string $text): void
    {
        $plain=$text;
        for ($round=0;$round<3;$round++) {
            $decoded=html_entity_decode(rawurldecode($plain),ENT_QUOTES|ENT_HTML5,'UTF-8');
            if ($decoded===$plain || !mb_check_encoding($decoded,'UTF-8')) break;
            $plain=$decoded;
        }
        $plain=strtr($plain, ['。'=>'.','．'=>'.','｡'=>'.','／'=>'/','：'=>':','\\'=>'/']);
        $plain=preg_replace('/[\p{Cf}\x{FE0F}]/u','',$plain)??$plain;
        // Inspect nested destinations as well as the containing link.
        $matches=preg_match_all(
            '~(?:[a-z][a-z0-9+.-]*:\s*/\s*/|(?<![:/])//)[^\s<>"\x27]+|'
            .'(?<![\pL\pN_@.-])(?:[\pL\pN](?:[\pL\pN-]{0,61}[\pL\pN])?\.)+(?:[\pL]{2,63}|xn--[a-z0-9-]{2,59})(?![\pL\pN_-])|'
            .'(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])~iu',
            $plain,$links
        );
        if ($matches===false || preg_match('/(?:^|\s|[=(&])(?:javascript|data|file|intent|mailto|tel|blob|ftp|magnet):/iu',$plain)) {
            self::rejected();
        }
        foreach ($links[0] as $value) {
            $candidate=rtrim($value,'.,!?;)]}');
            $uri=preg_replace('~^((?:[a-z][a-z0-9+.-]*):)\s*/\s*/~i','$1//',$candidate)??$candidate;
            if (!str_contains($uri,'://')) $uri='https:'.(str_starts_with($uri,'//')?'':'//').$uri;
            $parts=parse_url($uri);
            if (!is_array($parts) || isset($parts['user']) || isset($parts['pass']) ||
                !in_array(strtolower($parts['scheme']??''),['http','https'],true) ||
                !in_array($parts['port']??null,[null,443,80],true) ||
                !self::approvedHost($parts['host']??'')) self::rejected();

            if (preg_match('~\.(?:pdf|docx?|pptx?|xlsx?|odt|epub|zip|rar|7z)(?:$|/)~i',$parts['path']??'')) {
                throw new NuFailure(422,'COMMUNITY_DOCUMENT','Share the official information page. Direct links to documents cannot be posted in Community.');
            }

            // A first-party wrapper should not carry a second, external destination.
            $tail=($parts['path']??'').' '.($parts['query']??'').' '.($parts['fragment']??'');
            if (preg_match_all('~(?:[a-z][a-z0-9+.-]*://|(?<=[=?&])//)([^/\s?#&]+)~i',$tail,$targets)) {
                foreach ($targets[1] as $target) {
                    if (!self::approvedHost(rtrim($target,'.,!?;)]}'))) self::rejected();
                }
            }
        }
    }

    private static function approvedHost(string $value): bool
    {
        $host=strtolower(rtrim($value,'.'));
        if (in_array($host,self::APPROVED_HOSTS,true)) return true;
        foreach (self::FIRST_PARTY as $root) {
            if ($host===$root || str_ends_with($host,'.'.$root)) return true;
        }
        return false;
    }

    private static function rejected(): never
    {
        throw new NuFailure(422,'COMMUNITY_LINK','Only official NOUN and NOUN Update links can be shared. Remove the other link and try again.');
    }

    /** Reject document signatures even when a document was given a media filename. */
    public static function mediaOnly(string $file): void
    {
        $stream=fopen($file,'rb');
        if (!is_resource($stream)) throw new NuFailure(422,'COMMUNITY_FORMAT','The attachment could not be checked.');
        try {
            $start=fread($stream,1024);
            fseek($stream,max(0,(int)filesize($file)-65557));
            $end=stream_get_contents($stream);
        } finally {
            fclose($stream);
        }
        if (!is_string($start) || !is_string($end) ||
            str_contains($start,'%PDF-') || str_contains($end,'%%EOF') ||
            str_starts_with($start,"PK\x03\x04") || str_contains($end,"PK\x05\x06") ||
            str_starts_with($start,"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1") ||
            str_starts_with(ltrim($start),'{\rtf')) {
            throw new NuFailure(422,'COMMUNITY_DOCUMENT','Documents such as PDFs, Word files and exam summaries cannot be shared in Community. Choose a photo, video or audio file.');
        }
    }
}
