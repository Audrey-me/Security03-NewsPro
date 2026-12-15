# Security03-NewsPro
A Cloud Security news digest AI automated pipeline that creates a daily notification of cloud security news 

# Architecture 

```

EventBridge Scheduler (daily, Europe/London time)
        │
        ▼
Lambda (Python)
  1. Fetch news from RSS feeds              ← Lambda gets the news
  2. Remove already-sent stories
  3. Amazon Bedrock (Claude)                ← summarizes and sorts into the 3 categories
                                              + writes a short audio script
  4. ElevenLabs text to speech (optional)   ← MP3, skipped if out of credits or it fails
  5. Amazon SES                             ← sends email (+ MP3 if available)
  6. Amazon S3                              ← saves .md (+ .mp3) under 2026-12-December/
        │
        ▼
Your personal email

S3 lifecycle: Standard → Glacier Instant Retrieval after 30 days

                         ┌──────────────────────────────┐
                         │  EventBridge Scheduler       │
                         │  (daily, 07:00 your time)    │
                         └──────────────┬───────────────┘
                                        │ triggers
                                        ▼
┌────────────────┐   1. get key  ┌────────────────────────────────────┐
│ SSM Parameter  │◄──────────────│           AWS Lambda (Python)      │
│ Store          │               │                                    │
│ (ElevenLabs    │               │  fetch_feeds()   ──────────────────┼──► RSS feeds (internet)
│  API key)      │               │  filter_seen()   ──────────────────┼──► Remove already-sent stories
└────────────────┘               │                                    │
                                 │  summarize()     ──────────────────┼──► Amazon Bedrock (Claude)
                                 │  text_to_speech()──────────────────┼──► ElevenLabs text to speech (optional)
                                 │                                    │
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
                                   SNS ──►    personal          │ after 30 days 
                                   email      email             ▼               
                                                         Glacier Instant Retrieval 
                                                                        

  Behind the scenes:  Terraform builds all of it  ·  GitHub Actions tests + deploys  ·  IAM controls who can touch what
```

### Notes
- EventBridge Scheduler triggers the Lambda daily at 07:00 Europe/London time
- Lambda gets the ElevenLabs API key from SSM Parameter Store
- Fetches news from RSS feeds
- Filters out stories already sent (tracked in `state/seen.json` in S3)
- Calls Claude through Amazon Bedrock to sort the news into 3 categories (important developments, emerging opportunities, changes in the industry), summarize it with links to read more, and write a short audio script. Access uses the Lambda's IAM role, so there is no API key to store
- Sends the audio script to ElevenLabs text to speech to make an MP3 (optional: skipped if out of credits or the call fails)
- Sends the digest through SES to my personal email, with the MP3 attached if there is one
- Saves the digest (.md, plus .mp3 if there is one) to the S3 bucket in month folders, e.g. `digests/2026/12-december/`, and updates the monthly index (`index/2026-12.json`)
- S3 lifecycle moves each digest to Glacier Instant Retrieval after 30 days
- Lambda shuts down
- Logs stream to CloudWatch during the run, and an alarm emails me through SNS if a run fails

### Build plan
1. Build it by hand in the AWS Console first, to learn each step and how the services connect.
2. Then write the same setup in Terraform and deploy it with GitHub Actions.

# Tools

| Tool | What it's for |
|---|---|
| **EventBridge Scheduler** | The alarm clock: starts the Lambda once a day at my time, in my time zone. |
| **AWS Lambda** | The worker: runs the Python code for each run, then shuts down, so I only pay while it runs. |
| **RSS feeds** | Free news sources that list each site's latest articles in a format code can read. |
| **Amazon Bedrock (Claude Haiku 5.5)** | Sorts each article into the 3 topics, picks the important ones, writes the short summaries and the audio script. Called with the Lambda's IAM role, so no API key is needed. |
| **ElevenLabs** | Optional text to speech that turns the audio script into an MP3. |
| **SSM Parameter Store** | Keeps the ElevenLabs API key encrypted, so it never appears in the code or repo. |
| **Amazon SES** | Sends the finished HTML digest to my personal email. |
| **Amazon S3** | Stores every digest in year/month folders, plus the list of links already sent. |
| **S3 Glacier** | Cheap archive tier that each digest moves to after 30 days. |
| **CloudWatch** | Collects Lambda's logs and raises an alarm when a run fails. |
| **SNS** | Emails me when that CloudWatch alarm goes off. |
| **IAM** | Gives each service only the permissions it needs (e.g. Lambda can touch only its own bucket). |
| **Terraform** | Builds all the AWS resources from code, so I can rebuild or tear everything down with one command. |
| **GitHub Actions** | Runs tests and `terraform plan` on every pull request, and deploys when I merge to main. |
| **Python** | The language for the Lambda code (`feedparser` for RSS, `boto3` for AWS, including Bedrock for Claude). |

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

