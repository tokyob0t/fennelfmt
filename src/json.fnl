;; json.fnl --- minimal JSON decode for fennelfmt configuration

(local json {})

(fn decode-error [msg i]
  (error (.. "JSON parse error at char " i ": " msg) 0))

(fn skip-ws [s i]
  (var j i)
  (while true
    (let [c (string.sub s j j)]
      (if (or (= c " ") (= c "\n") (= c "\r") (= c "\t"))
          (set j (+ j 1))
          (lua "break"))))
  j)

(fn parse-string [s i]
  (when (not= (string.sub s i i) "\"")
    (decode-error "expected string" i))
  (var j (+ i 1))
  (var out [])
  (var done? false)
  (while (and (<= j (length s)) (not done?))
    (let [c (string.sub s j j)]
      (if (= c "\"")
          (do
            (set done? true)
            (set j (+ j 1)))
          (= c "\\")
          (let [e (string.sub s (+ j 1) (+ j 1))]
            (if (= e "\"") (do (table.insert out "\"") (set j (+ j 2)))
                (= e "\\") (do (table.insert out "\\") (set j (+ j 2)))
                (= e "/") (do (table.insert out "/") (set j (+ j 2)))
                (= e "b") (do (table.insert out "\b") (set j (+ j 2)))
                (= e "f") (do (table.insert out "\f") (set j (+ j 2)))
                (= e "n") (do (table.insert out "\n") (set j (+ j 2)))
                (= e "r") (do (table.insert out "\r") (set j (+ j 2)))
                (= e "t") (do (table.insert out "\t") (set j (+ j 2)))
                (= e "u")
                (let [hex (string.sub s (+ j 2) (+ j 5))]
                  (when (not (hex:match "^[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]$"))
                    (decode-error "invalid unicode escape" j))
                  (let [code (tonumber hex 16)]
                    (if (< code 0x80)
                        (table.insert out (string.char code))
                        (< code 0x800)
                        (table.insert out
                                      (string.char (+ 0xC0 (math.floor (/ code 64)))
                                                   (+ 0x80 (% code 64))))
                        (table.insert out
                                      (string.char (+ 0xE0 (math.floor (/ code 4096)))
                                                   (+ 0x80 (% (math.floor (/ code 64)) 64))
                                                   (+ 0x80 (% code 64)))))
                    (set j (+ j 6))))
                (decode-error "invalid escape" j)))
          (do
            (table.insert out c)
            (set j (+ j 1))))))
  (when (not done?)
    (decode-error "unterminated string" i))
  (values (table.concat out) j))

(fn parse-literal [s i literal value]
  (if (= (string.sub s i (+ i (length literal) -1)) literal)
      (values value (+ i (length literal)))
      (decode-error (.. "expected " literal) i)))

(fn parse-number [s i]
  (var j (if (= (string.sub s i i) "-") (+ i 1) i))
  (if (= (string.sub s j j) "0")
      (set j (+ j 1))
      (do
        (when (not (string.match (string.sub s j j) "%d"))
          (decode-error "expected number" i))
        (while (string.match (string.sub s j j) "%d")
          (set j (+ j 1)))))
  (when (= (string.sub s j j) ".")
    (set j (+ j 1))
    (when (not (string.match (string.sub s j j) "%d"))
      (decode-error "expected digit after decimal point" j))
    (while (string.match (string.sub s j j) "%d")
      (set j (+ j 1))))
  (let [c (string.sub s j j)]
    (when (or (= c "e") (= c "E"))
      (set j (+ j 1))
      (let [sign (string.sub s j j)]
        (when (or (= sign "+") (= sign "-"))
          (set j (+ j 1))))
      (when (not (string.match (string.sub s j j) "%d"))
        (decode-error "expected exponent digit" j))
      (while (string.match (string.sub s j j) "%d")
        (set j (+ j 1)))))
  (let [num (tonumber (string.sub s i (- j 1)))]
    (when (= nil num)
      (decode-error "invalid number" i))
    (values num j)))

(var parse-value nil)

(fn parse-array [s i]
  (var j (skip-ws s (+ i 1)))
  (local arr [])
  (if (= (string.sub s j j) "]")
      (values arr (+ j 1))
      (do
        (var done? false)
        (while (not done?)
          (let [(val next-j) (parse-value s j)]
            (table.insert arr val)
            (set j (skip-ws s next-j))
            (let [c (string.sub s j j)]
              (if (= c ",")
                  (set j (skip-ws s (+ j 1)))
                  (= c "]")
                  (do (set done? true) (set j (+ j 1)))
                  (decode-error "expected ',' or ']'" j)))))
        (values arr j))))

(fn parse-object [s i]
  (var j (skip-ws s (+ i 1)))
  (local obj {})
  (if (= (string.sub s j j) "}")
      (values obj (+ j 1))
      (do
        (var done? false)
        (while (not done?)
          (when (not= (string.sub s j j) "\"")
            (decode-error "expected object key string" j))
          (let [(key next-j) (parse-string s j)
                next-j (skip-ws s next-j)]
            (when (not= (string.sub s next-j next-j) ":")
              (decode-error "expected ':'" next-j))
            (let [(val next-j2) (parse-value s (skip-ws s (+ next-j 1)))]
              (tset obj key val)
              (set j (skip-ws s next-j2))
              (let [c (string.sub s j j)]
                (if (= c ",")
                    (set j (skip-ws s (+ j 1)))
                    (= c "}")
                    (do (set done? true) (set j (+ j 1)))
                    (decode-error "expected ',' or '}'" j))))))
        (values obj j))))

(set parse-value
     (fn [s i]
       (let [j (skip-ws s i)
             c (string.sub s j j)]
         (if (= c "{") (parse-object s j)
             (= c "[") (parse-array s j)
             (= c "\"") (parse-string s j)
             (= c "t") (parse-literal s j "true" true)
             (= c "f") (parse-literal s j "false" false)
             (= c "n") (parse-literal s j "null" nil)
             (or (= c "-") (string.match c "%d")) (parse-number s j)
             (decode-error "unexpected character" j)))))

(fn json.decode [s]
  (let [(val j) (parse-value s 1)
        j (skip-ws s j)]
    (when (<= j (length s))
      (decode-error "trailing content" j))
    val))

json
