// Run from the connector directory with go run ./cmd/package
package main

import (
	"archive/zip"
	"crypto/sha256"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
)

func must(err error) {
	if err != nil {
		panic(err)
	}
}
func main() {
	dir := "../dist"
	must(os.MkdirAll(dir, 0755))
	for _, target := range []string{"windows", "linux", "darwin"} {
		for _, arch := range []string{"amd64", "arm64"} {
			exe := "web-sync"
			if target == "windows" {
				exe += ".exe"
			}
			name := fmt.Sprintf("OpenBoard-Web-Sync-%s-%s.zip", target, arch)
			tmp, e := os.MkdirTemp("", "openboard-build-")
			must(e)
			path := filepath.Join(tmp, exe)
			cmd := exec.Command("go", "build", "-trimpath", "-buildvcs=false", "-ldflags", "-s -w", "-o", path, ".")
			cmd.Env = append(os.Environ(), "GOOS="+target, "GOARCH="+arch, "CGO_ENABLED=0")
			cmd.Stderr = os.Stderr
			must(cmd.Run())
			out, e := os.Create(filepath.Join(dir, name))
			must(e)
			archive := zip.NewWriter(out)
			add := func(src, dst string, mode os.FileMode) {
				data, err := os.ReadFile(src)
				must(err)
				header := &zip.FileHeader{Name: "web-sync/" + dst, Method: zip.Deflate}
				header.SetMode(mode)
				w, err := archive.CreateHeader(header)
				must(err)
				_, err = w.Write(data)
				must(err)
			}
			add("connector.json", "connector.json", 0644)
			add("README.md", "README.md", 0644)
			add(path, "bin/"+exe, 0755)
			must(archive.Close())
			must(out.Close())
			data, err := os.ReadFile(filepath.Join(dir, name))
			must(err)
			fmt.Printf("%x  %s\n", sha256.Sum256(data), name)
			must(os.RemoveAll(tmp))
		}
	}
}
