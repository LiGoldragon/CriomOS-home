;; Projects each explicitly visible skill of the pinned cohort into the skill
;; directory each harness reads: <out>/<surface>/skills/<module>/SKILL.md.
;; Arguments: out, then one "<root>=<revision>" per context repository.
(require '[clojure.java.io :as io]
         '[clojure.string :as str])
(import '[java.nio.file Files])

(def module-types
  ["vision" "intent" "spirit" "knowledge" "compensation" "role" "raw" "inquiry" "state"])

;; Every surface a harness reads, the harness its text is rendered for,
;; and whether it carries Codex's invocation policy file.
(def surfaces
  [{:directory ".claude/skills" :harness :claude}
   {:directory ".agents/skills" :harness :codex :codex-policy true}
   {:directory ".pi/skills" :harness :pi}
   {:directory ".opencode/skills" :harness :opencode}])

(defn fail [& parts]
  (binding [*out* *err*] (println (apply str parts)))
  (System/exit 1))

(defn header [body]
  (when (str/starts-with? body "---\n")
    (first (str/split (subs body 4) #"\n---\n" 2))))

(defn visible-skill? [{:keys [name body]}]
  (let [values (->> (some-> (header body) str/split-lines)
                    (keep #(some-> (re-matches #"visibility:(.*)" %) second str/trim)))
        value (first values)
        skill? (#{"skill" "legacy-harness"} value)
        kind (first (str/split name #":" 2))]
    (when-not (or (empty? values) (and (nil? (next values)) (or (= "start" value) skill?)))
      (fail "invalid visibility in " name ": " (pr-str values)))
    (and skill? (#{"knowledge" "vision" "role" "state"} kind))))

(defn user-only? [body]
  (boolean (some #(= "user-only: true" (str/trim %))
                 (some-> (header body) str/split-lines))))

(defn described
  "A module may carry no description, and a harness leaves out a skill that has
  none; the module's own name then stands for it."
  [{:keys [name body] :as module}]
  (if (some #(str/starts-with? % "description:") (some-> (header body) str/split-lines))
    module
    (assoc module :body (str "---\ndescription: " name "\n" (subs body 4)))))

(defn render-body
  "Keeps the lines selected for one harness; directive lines are dropped."
  [harness body]
  (loop [lines (re-seq #"[^\n]*\n|[^\n]+$" body)
         conditions []
         raw false
         out (StringBuilder.)]
    (if-let [line (first lines)]
      (let [directive (str/trim line)
            shown (every? first conditions)]
        (cond
          raw (if (= directive "{% endraw %}")
                (recur (rest lines) conditions false out)
                (recur (rest lines) conditions true (cond-> out shown (.append line))))
          (= directive "{% raw %}") (recur (rest lines) conditions true out)
          (= directive "{% endraw %}") (recur (rest lines) conditions false out)
          (#{"{% if claude %}" "{% if codex %}" "{% if pi %}" "{% if opencode %}"} directive)
          (recur (rest lines)
                 (conj conditions [(= (keyword (second (re-find #"if (\w+)" directive))) harness) false])
                 false out)
          (= directive "{% else %}")
          (recur (rest lines)
                 (if-let [[selected seen] (peek conditions)]
                   (if seen conditions (conj (pop conditions) [(not selected) true]))
                   conditions)
                 false out)
          (= directive "{% endif %}") (recur (rest lines) (if (seq conditions) (pop conditions) conditions) false out)
          :else (recur (rest lines) conditions false (cond-> out shown (.append line)))))
      (str out))))

(defn render [{:keys [harness]} {:keys [name body]}]
  (let [rendered (render-body harness body)]
    (cond
      (= harness :opencode)
      (if (str/starts-with? rendered "---\n")
        (str "---\nname: " name "\n" (subs rendered 4))
        (str "---\nname: " name "\n---\n" rendered))
      (and (= harness :claude) (user-only? body))
      (str/replace rendered "user-only: true" "disable-model-invocation: true")
      :else rendered)))

(defn symbolic-link? [file]
  (Files/isSymbolicLink (.toPath file)))

;; Temporary filesystem adapter. Curriculum's client module listing will
;; replace this traversal and supply identity, description and file together.
(def number-component "(?:0|[1-9][0-9]*)")
(def integer-version (re-pattern number-component))
(def full-version (re-pattern (str/join "\\." (repeat 3 number-component))))
(def span-version (re-pattern (str "(" number-component ")-(" number-component ")")))

(defn version-identity [version]
  (cond
    (re-matches full-version version) version
    (re-matches integer-version version) (str version ".0.0")
    (= version "all") version
    :else (when-let [[_ first-version last-version] (re-matches span-version version)]
            (when (< (bigint first-version) (bigint last-version))
              version))))

(defn module-stem [file]
  (let [file-name (.getName file)]
    (when-not (and (.isFile file) (not (symbolic-link? file)) (str/ends-with? file-name ".md"))
      (fail "not a module source: " file))
    (subs file-name 0 (- (count file-name) 3))))

(defn identify-module [kind topic version file source revision]
  (when-not (re-matches #"[a-z0-9-]+" topic)
    (fail "invalid topic: " file))
  (let [identity (when version (version-identity version))]
    (when (and version (nil? identity)) (fail "invalid version: " file))
    {:name (str/join ":" (cond-> [kind topic] version (conj version)))
     :identity (cond-> [kind topic] identity (conj identity))
     :body (slurp file)
     :source source
     :revision revision}))

(defn legacy-role-module [file revision]
  (identify-module "role" (module-stem file) nil file (str "role/" (.getName file)) revision))

(defn rooted-flat-module [file revision]
  (let [stem (module-stem file)
        [_ kind topic version] (re-matches #"([^:]+):([^:]+):([^:]+)" stem)]
    (when-not (and version (re-matches full-version version))
      (fail "invalid flat module name: " file))
    (identify-module kind topic version file (.getName file) revision)))

(defn kind-flat-module [kind file revision]
  (let [stem (module-stem file)
        [_ topic version] (re-matches #"([^_]+)_([^_]+)" stem)]
    (when-not version (fail "invalid kind-flat module name: " file))
    (identify-module kind topic version file (str kind "/" (.getName file)) revision)))

(defn singleton-modules [kind topic-dir revision]
  (let [topic (.getName topic-dir)]
    (when-not (and (.isDirectory topic-dir) (not (symbolic-link? topic-dir)))
      (fail "not a module topic directory: " topic-dir))
    (when-not (re-matches #"[a-z0-9-]+" topic)
      (fail "invalid topic: " topic-dir))
    (for [file (sort-by #(.getName %) (.listFiles topic-dir))]
      (identify-module kind topic (module-stem file) file
                       (str kind "/" topic "/" (.getName file)) revision))))

(defn directory-modules [root revision]
  (mapcat
    (fn [kind]
      (let [kind-dir (io/file root kind)]
        (if-not (.exists kind-dir)
          []
          (do
            (when-not (and (.isDirectory kind-dir) (not (symbolic-link? kind-dir)))
              (fail "not a module kind directory: " kind-dir))
            (mapcat
              (fn [entry]
                (cond
                  (and (not (.isDirectory entry)) (str/includes? (.getName entry) "_"))
                  [(kind-flat-module kind entry revision)]

                  (and (= kind "role") (.isFile entry))
                  [(legacy-role-module entry revision)]

                  :else (singleton-modules kind entry revision)))
              (sort-by #(.getName %) (.listFiles kind-dir)))))))
    module-types))

(defn rooted-flat-modules [root revision]
  (let [prefixes (set module-types)]
    (for [file (sort-by #(.getName %) (.listFiles (io/file root)))
          :let [name (.getName file)]
          :when (and (str/includes? name ":") (prefixes (first (str/split name #":" 2))))]
      (rooted-flat-module file revision))))

(defn modules [root revision]
  (concat (directory-modules root revision) (rooted-flat-modules root revision)))

(let [[out & sources] *command-line-args*
      all (mapcat #(apply modules (str/split % #"=" 2)) sources)
      skills (mapv described (filter visible-skill? all))
      duplicates (->> all
                      (group-by :identity)
                      vals
                      (filter #(> (count %) 1))
                      (mapcat #(map :name %))
                      distinct
                      sort)]
  (when (empty? sources) (fail "no context repository given"))
  (when (seq duplicates) (fail "duplicate module ids: " (str/join " " duplicates)))
  (doseq [surface surfaces
          module skills
          :let [dir (io/file out (:directory surface) (:name module))]]
    (.mkdirs dir)
    (spit (io/file dir "SKILL.md") (render surface module))
    (when (and (:codex-policy surface) (user-only? (:body module)))
      (.mkdirs (io/file dir "agents"))
      (spit (io/file dir "agents" "openai.yaml") "policy:\n  allow_implicit_invocation: false\n")))
  ;; One line per projected skill: id, repository revision, source path.
  (.mkdirs (io/file out))
  (spit (io/file out "modules")
        (str/join (for [{:keys [name revision source]} (sort-by :name skills)]
                    (str name " " revision " " source "\n")))))
