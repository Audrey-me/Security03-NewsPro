# Security03-NewsPro
A Cloud Security news digest AI automated pipeline that creates a daily notification of cloud security news 

# Architecture 

```
                         ┌──────────────────────────────┐
                         │  EventBridge Scheduler       │
                         │  (daily, 07:00 your time)    │
                         └──────────────┬───────────────┘
                                        │ triggers
                                        ▼
┌───────────────┐   1. get key   ┌────────────────────────────────────┐
│ SSM Parameter │◄───────────────│           AWS Lambda (Python)      │
│ Store         │                │                                    │
│ (Claude key)  │                │  fetch_feeds()   ──────────────────┼──► RSS feeds (internet)
└───────────────┘                │  filter_seen()                     │
                                 │  summarize()     ──────────────────┼──► Claude API
                                 │  render_email()                    │
                                 │  send_email()    ──┐               │
                                 │  save_digest()   ──┼──┐            │
                                 └───────────┬────────┼──┼────────────┘
                                             │        │  │
                                  logs auto  │        │  │
                                             ▼        ▼  ▼
                              ┌──────────────┐ ┌───────┐ ┌─────────────────────────────┐
                              │ CloudWatch   │ │  SES  │ │ S3 bucket                   │
                              │ Logs + alarm │ └───┬───┘ │  digests/2026/12-december/  │
                              └──────┬───────┘     │     │  index/2026-12.json         │
                                     │ on error    ▼     │  state/seen.json            │
                                     ▼          Your     └──────┬───────────────┬──────┘
                                   SNS ──►    personal          │ after 30 days │ (later)
                                   email      email             ▼               ▼
                                                         ┌────────────┐  ┌──────────────────┐
                                                         │  Glacier   │
                                                                         └──────────────────┘

  Behind the scenes:  Terraform builds all of it  ·  GitHub Actions tests + deploys  ·  IAM controls who can touch what
```

### Notes
- EventBridge Scheduler triggers the Lambda daily 
- Lambda gets the Claude API key from SSM Parameter Store
- Fetches news from RSS feeds 
- Filters out news already sent 
- Claude API sorts the news into topics (important developments, emerging opportunities, changes in the industry) and summarizes it with links to read more 
- Lambda sends the digest through SES to my personal email 
- saves the digest to the S3 bucket in month folders (moved to Glacier after 30 days) 
- Lambda shuts down. 
- Logs stream to CloudWatch during the run, and an alarm emails me through SNS if a run fails. 

# Tools

| Tool | What it's for |
|---|---|
| **EventBridge Scheduler** | The alarm clock: starts the Lambda once a day at my time, in my time zone. |
| **AWS Lambda** | The worker: runs the Python code for each run, then shuts down, so I only pay while it runs. |
| **RSS feeds** | Free news sources that list each site's latest articles in a format code can read. |
| **Claude API (Haiku 5.5)** | Sorts each article into the 3 topics, picks the important ones and writes the short summaries. |
| **SSM Parameter Store** | Keeps the Claude API key encrypted, so it never appears in the code or repo. |
| **Amazon SES** | Sends the finished HTML digest to my personal email. |
| **Amazon S3** | Stores every digest in year/month folders, plus the list of links already sent. |
| **S3 Glacier** | Cheap archive tier that each digest moves to after 30 days. |
| **CloudWatch** | Collects Lambda's logs and raises an alarm when a run fails. |
| **SNS** | Emails me when that CloudWatch alarm goes off. |
| **IAM** | Gives each service only the permissions it needs (e.g. Lambda can touch only its own bucket). |
| **Terraform** | Builds all the AWS resources from code, so I can rebuild or tear everything down with one command. |
| **GitHub Actions** | Runs tests and `terraform plan` on every pull request, and deploys when I merge to main. |
| **Python** | The language for the Lambda code (`feedparser` for RSS, `anthropic` for Claude, `boto3` for AWS). |

# Cost Estimation
This should cost about **$0.10–0.20/month** in total. Almost all of the cost is the AI API. The AWS parts come to a few cents a month because the usage is so small and mostly within the free tier.

Estimates assume us-east-1, 30 runs a month, and list prices at the time of writing. Check them with the [AWS Pricing Calculator](https://calculator.aws/).

### AWS (per month)

| Service | Usage | Free tier | Cost |
|---|---|---|---|
| Lambda | 30 runs × ~60s × 512 MB ≈ 900 GB-seconds | 400,000 GB-seconds, every month | $0 |
| EventBridge Scheduler | 30 triggers | 14 million, every month | $0 |
| SSM Parameter Store | 1 standard SecureString, ~30 reads | Standard parameters are free; uses the AWS-managed KMS key | $0 |
| SES | ~30 emails | $0.10 per 1,000 after the 12-month free tier | ~$0.003 |
| S3 Standard | ~60 small files, a few MB | – | < $0.01 |
| S3 Glacier | Lifecycle transitions plus tiny storage | – | < $0.01 |
| CloudWatch Logs + 1 alarm | A few MB of logs | 5 GB of logs and 10 alarms free | $0 |
| SNS | Only sends when a run fails | 1,000 emails free | $0 |
| **AWS total** | | | **~$0.01–0.05** |

### AI model: Claude Haiku 5.5 (add your preferred AI model)

Each run sends about 30 articles (title plus snippet), roughly 15k tokens in and 3–4k tokens out.

| Model | Price per 1M tokens (in / out) | Per day | Per month |
|---|---|---|---|
| Claude Haiku 5.5 | $0.10 / $0.50 | ~$0.004 | ~$0.10 |

The AI provider sits behind one `summarize()` function, so it can be swapped for another model (for example a free-tier API) by changing one file and one setting.