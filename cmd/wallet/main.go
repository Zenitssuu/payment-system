package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"
)


func main(){
	logger := slog.New(slog.NewTextHandler(os.Stdout,nil))

	// router: maps each request to its handler
	mux := http.NewServeMux()

	mux.HandleFunc("GET /healthz",func(w http.ResponseWriter, r *http.Request){
		logger.Info("health check", "remote", r.RemoteAddr)
		w.Header().Set("Content-Type","application/json")
		w.Write([]byte(`{"Status":"OK"}` + "\n"))
	})

	// server config (not started yet)
	srv := &http.Server{
		Addr: 				":8081",
		Handler:			mux,
		ReadHeaderTimeout: 	5*time.Second,
	}

	// ctx is cancelled on Ctrl+C or SIGTERM
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)

	// stop listening for signals when main returns
	defer stop()

	// run in a goroutine because ListenAndServe blocks
	go func ()  {
		logger.Info("wallet service listening","addr",srv.Addr)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed){
			logger.Error("server failed","err",err)
			os.Exit(1)
		}
	}()

	// block until a stop signal arrives
	<-ctx.Done()
	logger.Info("shutting down gracefully")

	// give active requests up to 10s to finish
	shutdownCtx, cancel := context.WithTimeout(context.Background(),10*time.Second)
	defer cancel()

	// stop accepting new connections and wait for active requests;
	// returns "context deadline exceeded" if they take longer than 10s
	if err := srv.Shutdown(shutdownCtx); err != nil{
		logger.Error("Shutdown failed","err",err)
	}

	logger.Info("server stopped")

}