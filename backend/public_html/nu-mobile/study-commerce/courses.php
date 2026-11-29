<?php
declare(strict_types=1);

require_once __DIR__.'/wallet.php';
require_once dirname(__DIR__).'/summary-library.php';

function nu_summary_source(array $config): PDO
{
    return nu_connect($config['summary_db']??$config['wallet_db']);
}

function nu_summary_catalogue(PDO $source,string $q,int $page): array
{
    $page=max(1,min(10000,$page));
    $code="REPLACE(UPPER(TRIM(course_code)), ' ', '')";
    $term=strtr(substr(strtoupper(preg_replace('/\s+/','',trim($q))??''),0,24),['!'=>'!!','%'=>'!%','_'=>'!_']);
    $s=$source->prepare("SELECT DISTINCT $code AS course_code FROM extracted_texts
        WHERE extracted_text IS NOT NULL AND CHAR_LENGTH(extracted_text)>100 AND $code LIKE ? ESCAPE '!'
        ORDER BY course_code LIMIT 41 OFFSET ".(($page-1)*40));
    $s->execute(['%'.$term.'%']);
    $rows=$s->fetchAll(PDO::FETCH_COLUMN);
    $items=[];
    foreach(array_slice($rows,0,40) as $value){
        if(is_string($value)&&preg_match('/^[A-Z]{2,5}[0-9]{3}$/D',$value))
            $items[]=['course_code'=>$value,'title'=>'Unit-by-unit revision'];
    }
    return ['items'=>$items,'has_more'=>count($rows)>40];
}

/**
 * Adapt the website's cached summary to the mobile reader. Its headings are
 * top-level keys and its study notes are plain text blocks.
 */
function nu_mobile_summary_display(array $summary): array
{
    $labels = [
        'overview'=>'Unit overview',
        'key_points'=>'Key points',
        'key_concepts'=>'Key concepts',
        'key_terms'=>'Key terms',
        'worked_examples'=>'Worked examples',
        'exam_tips'=>'Exam tips',
        'revision_questions'=>'Quick review',
    ];
    $deduplicate = static function (array $lines): array {
        $seen = [];
        $unique = [];
        foreach ($lines as $line) {
            $key = strtolower(trim(preg_replace('/\s+/u', ' ', $line) ?? $line, " \t\n\r.!?"));
            if ($key === '' || isset($seen[$key])) continue;
            $seen[$key] = true;
            $unique[] = $line;
        }
        return $unique;
    };
    $paragraphs = static function (mixed $node) use (&$paragraphs, $deduplicate): array {
        if (is_string($node) || is_numeric($node)) {
            $value = trim((string)$node);
            return $value === '' ? [] : [$value];
        }
        if (!is_array($node)) return [];
        $lead = $node['term'] ?? $node['title'] ?? $node['question'] ?? null;
        $lines = [];
        foreach ($node as $key => $value) {
            if (is_string($lead) && in_array($key, ['term','title','question'], true) && $value === $lead) continue;
            foreach ($paragraphs($value) as $line) $lines[] = $line;
        }
        $lead = is_string($lead) ? trim($lead) : '';
        if ($lead === '') return $deduplicate($lines);
        if (!$lines) return [$lead];
        $lines = $deduplicate($lines);
        // Drop a separate definition when the explanation already starts with
        // that full sentence. Keep distinct examples and clarifications.
        $definition = $node['definition'] ?? null;
        $explanation = $node['explanation'] ?? null;
        if (is_string($definition) && is_string($explanation) && trim($definition) !== '') {
            $definition = trim($definition);
            $prefix = rtrim($definition, '.!?');
            $pattern = '/^'.preg_quote($prefix, '/').'[.!?]\s+\S/iu';
            if ($prefix !== '' && preg_match($pattern, trim($explanation))) {
                $lines = array_values(array_filter($lines, static fn(string $line): bool => $line !== $definition));
            }
        }
        return [$lead.' — '.implode(' ', $lines)];
    };

    if (isset($summary['term']) && (isset($summary['definition']) || isset($summary['explanation']))) {
        return ['Key terms'=>implode("\n\n", $paragraphs($summary))];
    }

    $display = [];
    foreach ($summary as $key => $value) {
        // The reader already presents the unit title above these sections.
        if (in_array($key, ['unit_title','module_title','course_code'], true)) continue;
        $lines = $paragraphs($value);
        if (!$lines) continue;
        $heading = is_int($key) ? 'Study notes' : ($labels[$key] ?? ucfirst(str_replace('_', ' ', $key)));
        if (is_array($value) && array_is_list($value) && count($lines) > 1) {
            $lines = array_map(static fn(string $line): string => str_contains($line, "\n") ? $line : '• '.$line, $lines);
        }
        $block = implode("\n\n", $lines);
        $display[$heading] = isset($display[$heading]) ? $display[$heading]."\n\n".$block : $block;
    }
    return $display;
}

final class NuCentralCourseSummaries
{
    private ?PDO $source=null;

    public function __construct(private readonly NuStudyWallet $buyer,private readonly array $config) {}

    private function code(mixed $value): string
    {
        $code=is_string($value)?strtoupper(preg_replace('/\s+/','',trim($value))??''):'';
        if(!preg_match('/^[A-Z]{2,5}[0-9]{3}$/D',$code))throw new NuFailure(422,'INVALID_COURSE','Enter a supported course code.');
        return $code;
    }

    private function price(): int
    {
        $price=filter_var((string)($this->config['course_summary_price']??env_value('SUMMARY_PRICE','500')),FILTER_VALIDATE_INT);
        if($price===false||$price<0||$price>2000000)throw new NuFailure(503,'SUMMARY_PRICE_SETUP','Course Summary pricing is unavailable.');
        return $price;
    }

    public function access(mixed $value): array
    {
        $code=$this->code($value);
        return ['has_access'=>$this->buyer->courseAccess($code),'price'=>$this->price()];
    }

    private function material(string $code): array
    {
        $engine=$this->config['root'].'/course/lib/summary_engine.php';
        if(!is_file($engine))throw new NuFailure(503,'SUMMARY_ENGINE','The website’s Course Summary engine is not ready.');
        require_once dirname(__DIR__).'/course-environment.php';
        require_once $engine;
        $this->source??=nu_summary_source($this->config);
        $course=get_course_text($this->source,$code);
        $sections=$course?split_course_into_sections($course['text']):[];
        if(!$sections)throw new NuFailure(404,'SUMMARY_SOURCE','Complete course material for this summary is not available. No payment was taken for this request.');
        return [$course['source_hash'],array_values($sections)];
    }

    private function summary(string $code,string $hash,int $index,array $section): array
    {
        if($cached=cached_section($this->source,$code,$hash,$index))return $cached['summary'];
        $lock=acquire_summary_generation_lock('nounsum:'.hash('sha256',$code.'|'.$hash.'|'.SUMMARY_PROMPT_VERSION.'|'.$index));
        if($lock===false)throw new NuFailure(409,'SUMMARY_IN_PROGRESS','This unit is being prepared. Try again in a moment.');
        try{
            if($cached=cached_section($this->source,$code,$hash,$index))return $cached['summary'];
            $generated=call_openai_for_summary($code,$section);
            $summary=$generated['summary']??null;
            if(!is_array($summary)||!$summary)throw new RuntimeException('Empty generated summary.');
            try{$this->source->query('SELECT 1')->closeCursor();}
            catch(Throwable){$this->source=nu_summary_source($this->config);}
            $s=$this->source->prepare('INSERT INTO course_summaries_v2
                (course_code,source_hash,prompt_version,section_index,module_title,unit_title,
                 summary_json,model,openai_response_id,created_at,updated_at)
                VALUES (?,?,?,?,?,?,?,?,?,NOW(),NOW())
                ON DUPLICATE KEY UPDATE summary_json=VALUES(summary_json),model=VALUES(model),
                openai_response_id=VALUES(openai_response_id),updated_at=NOW()');
            $s->execute([$code,$hash,SUMMARY_PROMPT_VERSION,$index,$section['module_title'],$section['unit_title'],
                json_encode($summary,JSON_THROW_ON_ERROR|JSON_INVALID_UTF8_SUBSTITUTE),$generated['model'],$generated['response_id']??null]);
            return $summary;
        }catch(NuFailure $e){throw $e;}
        catch(Throwable $e){
            error_log('[CENTRAL STUDY] Summary generation failed: '.get_class($e));
            throw new NuFailure(503,'SUMMARY_GENERATION','This unit could not be prepared. Try again shortly. No payment was taken for this request.');
        }finally{release_summary_generation_lock($lock);}
    }

    public function open(array $body): array
    {
        $code=$this->code($body['course_code']??null);
        $confirmed=$body['expected_price']??null;
        $price=$this->price();
        $hasAccess=$this->buyer->courseAccess($code);
        if(!$hasAccess&&(!is_int($confirmed)||$confirmed!==$price))
            throw new NuFailure(409,'PRICE_CHANGED','Review the current Course Summary price before continuing.');
        $this->buyer->rate('course-open',18);
        if(!$hasAccess&&(int)$this->buyer->wallet()['balance_minor']<$price*100)
            throw new NuFailure(402,'INSUFFICIENT_BALANCE','Your central wallet balance is too low for this summary.');
        [$hash,$sections]=$this->material($code);
        $deducted=false;
        if(!$hasAccess){
            // Prepare usable content before taking money. No database transaction spans the AI call.
            $this->summary($code,$hash,0,$sections[0]);
            $deducted=$this->buyer->unlockCourse($code,$this->price()*100,$confirmed*100);
        }
        $last=min(count($sections)-1,$this->buyer->progress($code,$hash,SUMMARY_PROMPT_VERSION));
        $items=[];
        foreach($sections as $index=>$section)$items[]=['index'=>$index,'module_title'=>$section['module_title'],'unit_title'=>$section['unit_title']];
        return ['course_code'=>$code,'sections'=>$items,'total_sections'=>count($items),'last_revealed_section'=>$last,
            'next_section_index'=>$last+1<count($items)?$last+1:null,'deducted'=>$deducted];
    }

    public function section(array $body): array
    {
        $code=$this->code($body['course_code']??null);
        $index=$body['section_index']??null;
        if(!is_int($index)||$index<0)throw new NuFailure(422,'SUMMARY_SECTION','Select a valid summary unit.');
        if(!$this->buyer->courseAccess($code))throw new NuFailure(403,'SUMMARY_LOCKED','Open your Course Summary to unlock its units.');
        $this->buyer->rate('course-unit',45);
        [$hash,$sections]=$this->material($code);
        if(!isset($sections[$index]))throw new NuFailure(404,'SUMMARY_UNIT','This summary unit is unavailable.');
        $last=$this->buyer->progress($code,$hash,SUMMARY_PROMPT_VERSION);
        if($index>$last+1)throw new NuFailure(409,'SUMMARY_ORDER','Open the previous unit first.');
        $summary=$this->summary($code,$hash,$index,$sections[$index]);
        $last=$this->buyer->reveal($code,$hash,SUMMARY_PROMPT_VERSION,$index);
        return ['section_index'=>$index,'section'=>nu_mobile_summary_display($summary),'last_revealed_section'=>$last,
            'next_section_index'=>$last+1<count($sections)?$last+1:null];
    }
}
