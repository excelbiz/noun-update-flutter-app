<?php
declare(strict_types=1);

/**
 * Use the website solver as the only answer and billing engine. Its existing
 * session cookie, CSRF protection, wallet checks and purchase dedupe still run.
 * No HTTP redirect is followed and nothing is sent to a third-party host.
 */
final class NuTmaRelay {
    private CurlHandle $curl;
    private string $controller='/api/premium-tma/answer.php';
    private const ORIGIN='https://nounupdate.com';
    public function __construct(string $cookieName,string $token,string $userAgent) {
        if(!function_exists('curl_init')||!preg_match('/^[a-zA-Z0-9_\-]{1,80}$/D',$cookieName)
            ||!preg_match('/^[a-f0-9]{64}$/D',$token)||strpbrk($userAgent,"\r\n\0")!==false) {
            throw new NuFailure(503,'TMA_SOLVER_SETUP','The TMA Solver connection is not ready.');
        }
        if (session_status()===PHP_SESSION_ACTIVE) session_write_close();
        $this->curl=curl_init();
        curl_setopt_array($this->curl,[
            CURLOPT_COOKIEFILE=>'',CURLOPT_COOKIE=>$cookieName.'='.$token,
            CURLOPT_CONNECTTIMEOUT=>4,CURLOPT_FOLLOWLOCATION=>false,
            // Central Auth revokes a token if the browser fingerprint changes.
            CURLOPT_PROTOCOLS=>CURLPROTO_HTTPS,CURLOPT_USERAGENT=>$userAgent,
        ]);
    }

    public function __invoke(string $intent,?array $body=null,string $csrf='',int $price=0): array {
        $result=$this->request($intent,$body,$csrf,$price);
        if ($intent==='quote'&&in_array($result[0],[404,405],true)&&$this->controller==='/api/premium-tma/answer.php') {
            $this->controller='/api/premium-tma/mobile.php';
            return $this->request('quote',null,'',0);
        }
        return $result;
    }

    private function request(string $intent,?array $body,string $csrf,int $price): array {
        $path=match($intent){
            'quote'=>$this->controller.'?mobile_quote=1',
            'portal'=>'/premium-tma-portal',
            'answer'=>$this->controller,
        };
        $raw='';
        $options=[
            CURLOPT_URL=>self::ORIGIN.$path,
            CURLOPT_HTTPHEADER=>$intent==='answer'?[
                'Accept: application/json','Content-Type: application/json',
                'Origin: '.self::ORIGIN,'Referer: '.self::ORIGIN.'/premium-tma-portal',
                'X-TMA-CSRF: '.$csrf,'X-NOUN-TMA-Expected-Price-Minor: '.$price,
            ]:['Accept: '.($intent==='portal'?'text/html':'application/json')],
            CURLOPT_TIMEOUT=>$intent==='answer'?46:7,
            CURLOPT_WRITEFUNCTION=>static function($ch,string $part)use(&$raw):int {
                if(strlen($raw)+strlen($part)>750000)return 0;
                $raw.=$part;return strlen($part);
            },
        ];
        if ($intent==='answer') {
            $options[CURLOPT_POST]=true;
            $options[CURLOPT_POSTFIELDS]=json_encode($body,JSON_THROW_ON_ERROR);
        } else {
            $options[CURLOPT_HTTPGET]=true;
        }
        curl_setopt_array($this->curl,$options);
        $ok=curl_exec($this->curl);
        $status=(int)curl_getinfo($this->curl,CURLINFO_RESPONSE_CODE);
        if ($ok!==true) return [0,''];
        return [$status,$raw];
    }
}

final class NuMobileTmaSolver {
    public function __construct(private Closure $relay, private ?int $requiredPrice=null) {}

    public function configuration(): array {
        [$status,$raw]=($this->relay)('quote');
        $data=json_decode($raw,true,16);
        if ($status===401) {
            throw new NuFailure(503,'TMA_SESSION_SETUP','The website solver could not verify the mobile sign-in.');
        }
        if ($status===503 && ($data['code']??null)==='controller_needs_price_hook') {
            throw new NuFailure(503,'TMA_PRICE_HOOK','The live TMA controller needs the mobile price hook.');
        }
        if ($status!==200||!is_array($data)||($data['ok']??null)!==true||($data['mobile_price_guard']??null)!==1
            ||!is_int($data['amount_minor']??null)||$data['amount_minor']<1||$data['amount_minor']>1000000
            ||($data['currency']??null)!=='NGN') {
            throw new NuFailure(503,'TMA_SOLVER_SETUP','The website solver is not accepting mobile requests yet. The archive remains free.');
        }
        if ($this->requiredPrice!==null && $data['amount_minor']!==$this->requiredPrice) {
            throw new NuFailure(503,'TMA_PRICE_SETUP','The website solver price needs to be confirmed by NOUN Update.');
        }
        return ['enabled'=>true,'amount_minor'=>$data['amount_minor'],'currency'=>'NGN'];
    }

    public function answer(array $input): array {
        $code=$this->validate($input,'course_code',5,12);
        if(!preg_match('/^[A-Z]{2,8}[0-9]{3,4}$/D',$code))throw new NuFailure(422,'TMA_COURSE','Enter a course code like GST101.');
        $question=$this->validate($input,'question',12,3200);
        $type=$input['question_type']??null;
        $tma=$input['tma']??null;
        if(!in_array($tma,['1','2','3'],true)) {
            throw new NuFailure(422,'TMA_ASSIGNMENT','Select TMA 1, 2 or 3.');
        }
        if(!in_array($type,['auto','fitg'],true)) {
            throw new NuFailure(422,'TMA_INPUT','Choose a valid question type.');
        }
        $options=$type==='fitg'?'':$this->validate($input,'options',3,3200);
        if ($type==='auto') {
            $choices=preg_split('/\R/u',$options,-1,PREG_SPLIT_NO_EMPTY)?:[];
            $choices=array_values(array_filter($choices,static fn(string $s)=>trim($s)!==''));
            if (count($choices)<2||count($choices)>8) {
                throw new NuFailure(422,'TMA_OPTIONS','Put two to eight answer options on separate lines.');
            }
        }
        // No portal request or wallet charge is possible without the quote
        // handshake. The web controller rechecks it before a debit.
        $price=$this->configuration()['amount_minor'];
        if (($input['expected_price_minor']??null)!==$price) {
            throw new NuFailure(409,'TMA_PRICE_CHANGED','Review the current price before checking this answer.');
        }
        [$status,$portal]=($this->relay)('portal');
        $csrf=$status===200?self::extractCsrf($portal):null;
        if ($csrf===null)throw new NuFailure(503,'TMA_SOLVER_SETUP','The website solver could not start a secure session. No answer was requested.');
        [$status,$raw]=($this->relay)('answer',['course_code'=>$code,'tma'=>$tma,'question_type'=>$type,'question'=>$question,'options'=>$options],$csrf,$price);
        $data=json_decode($raw,true,24);
        $providerCode=is_array($data)?($data['code']??''):'';
        if ($status===409&&$providerCode==='price_changed') {
            throw new NuFailure(409,'TMA_PRICE_CHANGED','The price changed before checkout. Review the current price first.');
        }
        if ($status===409&&$providerCode==='in_progress') {
            throw new NuFailure(409,'TMA_IN_PROGRESS','This question is still being checked. Wait a moment and retry the same question.');
        }
        if ($status!==200||!is_array($data)||($data['ok']??null)!==true) {
            if ($providerCode==='material_missing') {
                throw new NuFailure(404,'TMA_MATERIAL_MISSING','The solver could not find supporting course material for this code. No charge was made.');
            }
            if ($providerCode==='insufficient_evidence') {
                throw new NuFailure(422,'TMA_WEAK_EVIDENCE','The available material did not give a clear answer. No charge was made.');
            }
            if ($status===402||in_array($providerCode,['insufficient_balance','insufficient_funds'],true)) {
                throw new NuFailure(402,'TMA_WALLET_FUNDS','Your Central Wallet has insufficient funds.');
            }
            if ($status===429)throw new NuFailure(429,'TMA_LIMIT','Please wait a moment before asking another question.');
            if (in_array($status,[400,422],true))throw new NuFailure(422,'TMA_UNANSWERED','The solver could not use this question. Check the course, wording and options.');
            throw new NuFailure(503,'TMA_CHECK_RESULT','The answer could not be confirmed. Check your wallet history before trying the same question again.');
        }
        $answer=$data['answer']??null;
        $already=($data['already_paid']??false)===true;
        $charged=filter_var($data['charged_minor']??null,FILTER_VALIDATE_INT);
        if (!is_array($answer)||!is_string($answer['answer_text']??null)||trim($answer['answer_text'])===''
            ||($already?$charged!==0:$charged!==$price)) {
            throw new NuFailure(503,'TMA_CHECK_RESULT','The answer or charge could not be confirmed. Check your wallet history before trying again.');
        }
        $text=[];
        foreach(['answer_text'=>2400,'answer_label'=>16,'answer_source'=>32,'explanation'=>6500,'evidence_quote'=>2800,'material_reference'=>320,'confidence_label'=>40,'confidence_basis'=>500] as $field=>$max) {
            $text[$field]=is_string($answer[$field]??null)?mb_substr(trim($answer[$field]),0,$max):'';
        }
        $text['confidence_score']=self::number($answer['confidence_score']??null,0,100);
        $text['material_page']=self::number($answer['material_page']??null,1,100000);
        $text['material_line']=self::number($answer['material_line']??null,1,1000000);
        return ['answer'=>$text,'charged_minor'=>$charged,'already_paid'=>$already,'currency'=>'NGN'];
    }

    private static function number(mixed $value, int $min, int $max): ?int {
        return is_int($value)&&$value>=$min&&$value<=$max?$value:null;
    }

    private function validate(array $input,string $key,int $minimum,int $limit): string {
        $value=$input[$key]??null;
        if(!is_string($value)||!mb_check_encoding($value,'UTF-8')||mb_strlen(trim($value))<$minimum||mb_strlen($value)>$limit) {
            throw new NuFailure(422,'TMA_INPUT','Check the question, course code and answer options.');
        }
        return trim($value);
    }

    public static function extractCsrf(string $page): ?string {
        $doc=new DOMDocument();
        if (!@$doc->loadHTML($page,LIBXML_NONET|LIBXML_NOERROR|LIBXML_NOWARNING)) return null;
        $form=(new DOMXPath($doc))->query('//form[@id="tma-solver-form"]')->item(0);
        $csrf=$form instanceof DOMElement?$form->getAttribute('data-csrf'):'';
        return preg_match('/^[A-Za-z0-9_\-+.=\/]{16,256}$/D',$csrf)?$csrf:null;
    }
}
