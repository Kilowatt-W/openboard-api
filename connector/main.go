// OpenBoard Web Sync. One process per connector invocation.
package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

type M = map[string]any
type Config struct {
	Contract int
	Settings struct {
		Server, Token, Mode string
		Files, Deletes      bool
	}
}

const id = "web-sync"

var cfg Config
var httpClient = http.Client{Timeout: 120 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}

func ensure(ok bool, msg string) {
	if !ok {
		panic(msg)
	}
}
func encode(x any) []byte {
	b, e := json.Marshal(x)
	ensure(e == nil, "JSON encoding failed")
	return b
}
func decode(b []byte, x any) { ensure(json.Unmarshal(b, x) == nil, "Invalid OpenBoard response") }
func say(x M)                { fmt.Println(string(encode(x))) }
func num(x any) int64        { n, _ := x.(float64); return int64(n) }
func str(x any) string       { s, _ := x.(string); return s }
func hash(b []byte) string   { return fmt.Sprintf("%x", sha256.Sum256(b)) }
func api(method string, args M, out any) {
	req, e := http.NewRequest("POST", cfg.Settings.Server+"/api/"+method, bytes.NewReader(encode(args)))
	ensure(e == nil, "Invalid server URL")
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+cfg.Settings.Token)
	res, e := httpClient.Do(req)
	ensure(e == nil, "Cannot reach server. Check URL, TLS and network.")
	defer res.Body.Close()
	var reply struct {
		Ok    json.RawMessage
		Error *struct{ Message string }
	}
	if res.StatusCode == 401 {
		panic("Token expired or revoked")
	}
	if res.StatusCode == 403 {
		panic("Operation not permitted by role or token")
	}
	ensure(res.StatusCode == 200, fmt.Sprintf("Server: HTTP %d (%s)", res.StatusCode, method))
	ensure(json.NewDecoder(io.LimitReader(res.Body, 128<<20)).Decode(&reply) == nil, "Invalid server response")
	ensure(reply.Error == nil, "Server rejected "+method)
	if out != nil {
		decode(reply.Ok, out)
	}
}
func local(input []byte, args ...string) []byte {
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	exe := os.Getenv("OPENBOARD")
	ensure(exe != "", "OpenBoard CLI missing")
	cmd := exec.CommandContext(ctx, exe, args...)
	cmd.Stdin = bytes.NewReader(input)
	b, e := cmd.Output()
	ensure(e == nil, "Local OpenBoard command failed: "+args[0])
	return b
}
func obj(b []byte) M       { var v M; decode(b, &v); return v }
func cli(args ...string) M { return obj(local(nil, args...)) }
func save(k string, v any) { local(nil, "connector-state", id, "--set", k+"="+string(encode(v))) }
func outLines(lines []M) []byte {
	var b bytes.Buffer
	for _, line := range lines {
		b.Write(encode(line))
		b.WriteByte('\n')
	}
	return b.Bytes()
}

type Stats struct {
	Applied, Older, Refused, Skipped, Renumbered int
	Refusals                                     []struct{ ID, Reason string }
}

var older, renumbered, pushed, pulled, blocked, files, large int

func count(s Stats, side string) {
	older += s.Older
	renumbered += s.Renumbered
	if side == "server" {
		pushed += s.Applied
	} else {
		pulled += s.Applied
	}
	if s.Refused > 0 {
		reason := ""
		if len(s.Refusals) > 0 {
			reason = s.Refusals[0].Reason
		}
		panic(fmt.Sprintf("%s refused %d changes. Cursor held for retry. %s", side, s.Refused, reason))
	}
}
func apply(lines []M) {
	if len(lines) == 0 {
		return
	}
	var result Stats
	decode(local(outLines(lines), "apply"), &result)
	count(result, "client")
}
func push(lines []M) {
	for len(lines) > 0 {
		n := min(len(lines), 200)
		for n > 1 && len(encode(lines[:n])) > 25<<20 {
			n /= 2
		}
		var result Stats
		api("sync_push", M{"lines": lines[:n]}, &result)
		count(result, "server")
		lines = lines[n:]
	}
}
func allowed(row M, role string) bool {
	switch row["entity"] {
	case "task", "link", "time", "pin":
		return true
	}
	return role == "admin" || (row["entity"] == "lane" && row["op"] == "order" && row["field"] == "tasks")
}
func rows(data M, key string) []M {
	var result []M
	list, _ := data[key].([]any)
	for _, x := range list {
		result = append(result, x.(M))
	}
	return result
}

// Seed only records predating the client's feed. Use OpenBoard's minimum-clock convention.
func seed(device, role string, known map[string]bool) {
	data := cli("export")
	projects := map[string]string{}
	for _, t := range rows(data, "tasks") {
		projects[str(t["id"])] = str(t["project_id"])
	}
	var base []M
	for _, pair := range strings.Fields("project:projects lane:lanes label:labels cycle:cycles module:modules task:tasks pin:pins link:links outside:outside_links time:time_entries") {
		entity, section, _ := strings.Cut(pair, ":")
		for _, row := range rows(data, section) {
			key := str(row["id"])
			if known[entity+":"+key] {
				continue
			}
			project := str(row["project_id"])
			if entity == "project" {
				project = key
			}
			if project == "" {
				project = projects[str(row["task_id"])]
			}
			if project == "" {
				project = projects[str(row["source_item"])]
			}
			labels, _ := row["label_ids"].([]any)
			for _, k := range []string{"agent", "agent_session", "agent_claim", "label_ids"} {
				delete(row, k)
			}
			entry := M{"id": device + ":base-" + entity + "-" + key, "device": device, "clock": "0000000000001-0000-" + device, "at": data["exported_at"], "entity": entity, "entity_id": key, "project_id": project, "op": "create", "new": row}
			if !allowed(entry, role) {
				blocked++
				continue
			}
			base = append(base, entry)
			if len(labels) > 0 {
				base = append(base, M{"id": str(entry["id"]) + "-labels", "device": device, "clock": "0000000000001-0001-" + device, "at": data["exported_at"], "entity": "task", "entity_id": key, "project_id": project, "op": "set", "field": "label_ids", "new": labels})
			}
		}
	}
	push(base)
}
func sendChanges(device, role string, state M) {
	since := num(state["sent"])
	data := local(nil, "changes", "--since", strconv.FormatInt(since, 10))
	scanner := bufio.NewScanner(bytes.NewReader(data))
	scanner.Buffer(nil, 32<<20)
	known := map[string]bool{}
	var batch []M
	last := since
	for scanner.Scan() {
		row := obj(scanner.Bytes())
		last = num(row["seq"])
		if row["op"] == "create" {
			known[str(row["entity"])+":"+str(row["entity_id"])] = true
		}
		if row["device"] != device || str(row["origin"]) != "" {
			continue
		}
		if !allowed(row, role) {
			blocked++
			continue
		}
		batch = append(batch, row)
	}
	ensure(scanner.Err() == nil, "Change line too large")
	if state["seeded"] != true {
		seed(device, role, known)
		save("seeded", true)
	}
	push(batch)
	if last > since {
		save("sent", last)
	}
}
func receive(state M) {
	if state["started"] != true {
		var base []M
		api("sync_base", M{}, &base)
		apply(base)
		save("started", true)
	}
	since := num(state["received"])
	for {
		var lines []M
		api("sync_pull", M{"since": since}, &lines)
		if len(lines) == 0 {
			return
		}
		last := num(lines[len(lines)-1]["seq"])
		ensure(last > since, "Invalid server cursor")
		apply(lines)
		save("received", last)
		since = last
		if len(lines) < 250 {
			return
		}
	}
}

type Attachment struct {
	ID       string
	Task     string `json:"task_id"`
	Filename string
	Size     int64 `json:"size_bytes"`
	Path     string
	SHA      string `json:"sha256"`
}

func (a Attachment) key() string { return "f" + hash(encode([]string{a.Task, a.Filename, a.SHA})) }

const limit = 10 << 20

func readFile(a Attachment) []byte {
	info, err := os.Lstat(a.Path)
	ensure(err == nil && info.Mode().IsRegular() && info.Size() <= limit, "Local attachment missing or invalid")
	b, err := os.ReadFile(a.Path)
	ensure(err == nil && int64(len(b)) == a.Size, "Attachment changed during sync")
	return b
}
func download(a Attachment, task string) {
	var data string
	api("download", M{"id": a.ID}, &data)
	b, e := base64.StdEncoding.DecodeString(data)
	ensure(e == nil && len(b) <= limit && hash(b) == a.SHA, "Attachment checksum mismatch")
	f, e := os.CreateTemp("", "openboard-sync-*")
	ensure(e == nil, "Cannot stage attachment")
	defer os.Remove(f.Name())
	_, e = f.Write(b)
	closed := f.Close()
	ensure(e == nil && closed == nil, "Cannot save attachment")
	local(nil, "attach", task, filepath.Clean(f.Name()), "--name", a.Filename)
	files++
}
func attachments(state M, write bool) {
	export := cli("export")
	keys := map[string]string{}
	for _, p := range rows(export, "projects") {
		keys[str(p["id"])] = str(p["key"])
	}
	tasks := map[string]string{}
	for _, t := range rows(export, "tasks") {
		tasks[str(t["id"])] = keys[str(t["project_id"])] + "-" + strconv.FormatInt(num(t["number"]), 10)
	}
	localFiles := map[string]Attachment{}
	seen := map[string]bool{}
	for _, entry := range rows(export, "attachments") {
		tid := str(entry["task_id"])
		if seen[tid] || tasks[tid] == "" {
			continue
		}
		seen[tid] = true
		var list []Attachment
		decode(local(nil, "attachments", tasks[tid]), &list)
		for _, a := range list {
			if a.Size > limit || a.Size <= 0 {
				large++
				continue
			}
			a.Task = tid
			a.SHA = hash(readFile(a))
			localFiles[a.key()] = a
		}
	}
	var list []Attachment
	api("sync_files", M{}, &list)
	remote := map[string]Attachment{}
	for _, a := range list {
		if a.Size > limit || a.Size <= 0 {
			large++
			continue
		}
		ensure(len(a.SHA) == 64, "Remote attachment unavailable")
		remote[a.key()] = a
	}
	for key, a := range remote {
		task := tasks[a.Task]
		if task == "" {
			continue
		}
		if _, ok := localFiles[key]; !ok {
			if state[key] == true && cfg.Settings.Deletes && write {
				api("remove_attachment", M{"id": a.ID}, nil)
				save(key, false)
				files++
				continue
			}
			download(a, task)
		}
		if state[key] != true {
			save(key, true)
		}
	}
	for key, a := range localFiles {
		if _, ok := remote[key]; ok {
			continue
		}
		if state[key] == true && cfg.Settings.Deletes {
			local(nil, "detach", tasks[a.Task], a.ID)
			save(key, false)
			files++
			continue
		}
		if !write {
			continue
		}
		b := readFile(a)
		ensure(hash(b) == a.SHA, "Attachment changed during sync")
		api("upload", M{"task_id": a.Task, "filename": a.Filename, "data": base64.StdEncoding.EncodeToString(b)}, nil)
		save(key, true)
		files++
	}
}
func run() {
	ensure(len(os.Args) == 2 && (os.Args[1] == "run" || os.Args[1] == "check"), "Expected run or check")
	ensure(json.NewDecoder(os.Stdin).Decode(&cfg) == nil && cfg.Contract == 1, "Expected OpenBoard contract 1")
	cfg.Settings.Server = strings.TrimRight(strings.TrimSpace(cfg.Settings.Server), "/")
	u, e := url.Parse(cfg.Settings.Server)
	ensure(e == nil && u.Hostname() != "" && u.User == nil && u.RawQuery == "" && u.Fragment == "" && (u.Scheme == "https" || (u.Scheme == "http" && (u.Hostname() == "localhost" || u.Hostname() == "127.0.0.1" || u.Hostname() == "::1"))), "HTTPS required outside localhost")
	ensure(strings.HasPrefix(cfg.Settings.Token, "ob_"), "Personal token required")
	var info M
	api("sync_info", M{}, &info)
	ensure(num(info["protocol"]) == 1 && str(info["device"]) != "", "Unsupported server")
	role := str(info["role"])
	write := cfg.Settings.Mode == "both"
	ensure(!write || role == "admin" || role == "editor", "Select download or issue a write token")
	if os.Args[1] == "check" {
		say(M{"ok": true, "message": str(info["name"]) + " · " + role})
		return
	}
	device := str(cli("apply")["device"])
	ensure(device != "" && device != info["device"], "Use independent stores. Device IDs must differ.")
	state := cli("connector-state", id)["values"].(M)
	binding := hash(encode([]any{cfg.Settings.Server, info["device"], info["name"], device, cfg.Settings.Mode, role}))
	if state["binding"] == nil {
		save("binding", binding)
	} else {
		ensure(state["binding"] == binding, "Server, account, permission or direction changed. Review local data and reset connector.")
	}
	if write {
		sendChanges(device, role, state)
	}
	receive(state)
	if cfg.Settings.Files {
		attachments(state, write)
	}
	say(M{"status": fmt.Sprintf("↑ %d · ↓ %d · files %d · older %d · renumbered %d · role excluded %d · size excluded %d", pushed, pulled, files, older, renumbered, blocked, large)})
}
func main() {
	defer func() {
		if r := recover(); r != nil {
			msg, ok := r.(string)
			if !ok {
				msg = "Unexpected sync response"
			}
			if len(os.Args) > 1 && os.Args[1] == "check" {
				say(M{"ok": false, "message": msg})
			} else {
				say(M{"error": msg})
				os.Exit(1)
			}
		}
	}()
	run()
}
