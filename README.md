# Security03-NewsPro : Industry Intelligence System
An automated AI pipeline that emails me a daily digest of cloud security news.

# Architecture

```
                         ┌──────────────────────────────┐
                         │  EventBridge Scheduler       │
                         │  (daily, 07:00 London time)  │
                         └──────────────┬───────────────┘
                                        │ triggers
                                        ▼
┌────────────────┐  get key      ┌────────────────────────────────────┐
│ SSM Parameter  │◄──────────────│        AWS Lambda (Python)         │
│ Store          │               │                                    │
│ (ElevenLabs    │               │  fetch_feeds()   ──────────────────┼──► RSS feeds (internet)
│  API key)      │               │  filter_seen()   ──────────────────┼──► Remove already-sent stories
└────────────────┘               │  pick_stories()  ──────────────────┼──► Amazon Nova 2 Lite (Bedrock)
                                 │  summarize()     ──────────────────┼──► Amazon Nova 2 Lite (Bedrock)
                                 │  text_to_speech()──────────────────┼──► ElevenLabs (optional)
                                 │                                    │
                                 │  send_email()    ──┐               │
                                 │  mark_seen()     ──┼──┐            │
                                 │  save_digest()   ──┼──┤            │
                                 └───────────┬────────┼──┼────────────┘
                                             │        │  │
                                       logs  │        │  │
                                             ▼        ▼  ▼
                              ┌──────────────┐ ┌───────┐ ┌─────────────────────────────┐
                              │ CloudWatch   │ │  SES  │ │ S3 bucket                   │
                              │ Logs + alarm │ └───┬───┘ │  digests/2026/12-december/  │
                              └──────────────┘     │     │  state/seen.json            │
                                                   ▼     └──────────────┬──────────────┘
                                         My personal email              │ after 30 days
                                     (sent from my own domain)          ▼
                                                            Glacier Instant Retrieval

  Behind the scenes:  Terraform builds all of it  ·  IAM controls who can touch what
```

### How it works
- EventBridge Scheduler starts the Lambda every day at 07:00 Europe/London time
- Fetches the 10 newest stories from each RSS feed in `lambda/feeds.yaml`. A feed that fails is skipped, so the rest still run
- Filters out stories already sent (tracked in `state/seen.json` in S3)
- **Amazon Nova 2 Lite** (on Bedrock) picks the best story for each of 4 categories: important developments, emerging opportunities, changes in the industry, and research and innovation
- Emerging opportunities means funded opportunities in cloud: fully funded fellowships, calls for papers or speakers, and conference travel grants. They're rare, so this section only appears when there's a real one, and most days have 3 stories
- A second Nova call writes a 2-3 sentence summary of each chosen story. It only sees those 4 stories, so a summary can't describe the wrong article
- Recent stories come first. If a category has nothing new worth reading, it uses an older story I haven't been sent yet, labelled with its original date
- Research papers from arXiv are labelled "Research preprint", since they may not be peer reviewed yet
- ElevenLabs turns the summaries (without links) into an MP3. This is optional: if it fails or runs out of credits, the email goes out without audio
- SES emails me the digest from my own domain: the stories grouped by category, each with its summary and article link, with the MP3 attached
- The links are added to `state/seen.json` straight after the email, so a failed save can't send the same stories twice
- The digest (summaries and links, as a `.md` file) is saved to S3 in month folders, such as `digests/2026/12-december/2026-12-17.md`
- S3 lifecycle moves each digest to Glacier Instant Retrieval after 30 days
- Logs go to CloudWatch, and an alarm shows in the CloudWatch console if a run fails

# Example output

A real run, from the Lambda starting to the email arriving with its audio:

[example.webm](https://github.com/user-attachments/assets/b6d0bac0-7e14-4e8b-afd1-a574577dbbd6)

[Read the digest from this run](docs/example/digest-2026-12-17.md) as text, as it's saved to S3.

# Tools

| Tool | What it's for |
|---|---|
| **EventBridge Scheduler** | The alarm clock: starts the Lambda once a day at my time, in my time zone. |
| **AWS Lambda** | The worker: runs the Python code, then shuts down, so I only pay while it runs. |
| **RSS feeds** | Free news sources that list each site's latest articles in a format code can read. |
| **Amazon Bedrock (Nova 2 Lite)** | Picks the best story for each category and writes the short summaries. |
| **ElevenLabs** | Optional text to speech that turns the summaries into an MP3, attached to the email. |
| **SSM Parameter Store** | Keeps the ElevenLabs API key encrypted, so it never appears in the code, repo or Terraform state. |
| **Amazon SES** | Sends the digest. My domain is verified with DKIM, so the email passes the receiving server's checks. |
| **Route 53** | Hosts my domain's DNS. Terraform adds the DKIM records that SES needs. |
| **Amazon S3** | Stores every digest in year/month folders, plus the list of links already sent. |
| **S3 Glacier** | Cheap archive tier that each digest moves to after 30 days. |
| **CloudWatch** | Collects the Lambda's logs and raises an alarm when a run fails. |
| **IAM** | Gives each service only the permissions it needs (e.g. the Lambda can touch only its own bucket). |
| **Terraform** | Builds all the AWS resources from code, so I can rebuild or tear everything down with one command. Its state is kept in a private, versioned, encrypted S3 bucket. |
| **Python** | The Lambda code (`feedparser` for RSS, `boto3` for AWS, `elevenlabs` for audio). |

# Project layout

| Path | What's in it |
|---|---|
| `lambda/main.py` | The Lambda code: one function per step |
| `lambda/feeds.yaml` | The RSS feeds and the category each one usually covers |
| `lambda/requirements.txt` | The libraries packaged with the Lambda |
| `build.sh` | Packages the code and its libraries for Lambda |
| `terraform/` | All the AWS resources |

# How to Set Up the Project Yourself

You need an AWS account, a domain hosted in Route 53, access to Amazon Nova 2 Lite in Bedrock, and an ElevenLabs API key.

**1. Install the tools for running it locally**

```bash
python3 -m venv path/to/venv
source path/to/venv/bin/activate
python3 -m pip install -r lambda/requirements.txt boto3 python-dotenv
```

**2. Add your settings**

Create `.env` in the project folder:

```
ELEVENLABS_API_KEY=your-key
```

Create `terraform/terraform.tfvars`:

```hcl
my_email      = "you@example.com"
sender_domain = "yourdomain.com"
```

Both files are in `.gitignore`, so they never reach GitHub.

**3. Try it on your laptop**

```bash
aws login
python lambda/main.py
```

On a laptop, it doesn't send email. It saves the email preview, MP3 and digest in `output/` instead.

**4. Deploy**

Terraform keeps its state in a private S3 bucket, set in `terraform/versions.tf`. Create your own once, and put its name in that file:

```bash
BUCKET=yourproject-tfstate-$(aws sts get-caller-identity --query Account --output text)
aws s3api create-bucket --bucket $BUCKET --region us-east-1
aws s3api put-bucket-versioning --bucket $BUCKET --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket $BUCKET --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

Then:

```bash
./build.sh
cd terraform
terraform init
source ../.env
export TF_VAR_elevenlabs_api_key="$ELEVENLABS_API_KEY"
terraform apply
```

Click the verification link AWS emails you. New SES accounts can only send to verified addresses.

**5. Send a test digest**

```bash
aws lambda invoke --function-name newspro-digest --region us-east-1 --cli-read-timeout 300 /dev/stdout
```

Check your spam folder the first time, and mark the email as "Not spam".

**6. Turn on the daily run**

Set `schedule_enabled = true` in `terraform/terraform.tfvars`, then run `terraform apply` again.

After changing `main.py`, `feeds.yaml` or `requirements.txt`, run `./build.sh` before `terraform apply`, or the old code gets deployed.

# Adding a feed

Add a line to `lambda/feeds.yaml`, under the category it mostly covers:

```yaml
  - {name: Example Blog, url: "https://example.com/feed/", hint: developments}
```

`hint` is one of `developments`, `industry`, `opportunities` or `research`. It's only a suggestion: Nova still judges each story by its content. Then deploy:

```bash
./build.sh
cd terraform
source ../.env
export TF_VAR_elevenlabs_api_key="$ELEVENLABS_API_KEY"
terraform apply
```
