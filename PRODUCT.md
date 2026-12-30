# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Users

People running and connecting to the local Legacy Lab SQL Server demo.

## Product Purpose

Provide a practical, accessible guide to starting the lab, connecting its clients, and troubleshooting common problems.

## Operating Context

Docker runs the database engine and lab worker. SQL Server Management Studio is a client. The lab has Fabrix, Ledger, People, and Sales databases.

## Capabilities and Constraints

The guide is a static site suitable for GitHub Pages. It must not include passwords or imply that Point has been independently verified. The active local configuration is held outside the site in the lab's ignored `.env` file.

## Brand Commitments

The site is named "InLine".

## Evidence on Hand

The repository's README, Compose configuration, and lab scripts describe the demo and its operation.

## Product Principles

- Make safe startup and connection steps easy to find.
- Explain the distinction between the server, clients, and credentials.
- Surface destructive operations before users act.
